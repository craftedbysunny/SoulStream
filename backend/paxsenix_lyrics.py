"""Bounded PaxSenix lyrics bridge; credentials remain server-side."""
import asyncio
import json
import os
import re
from collections import deque
from time import monotonic

import httpx
from fastapi import APIRouter, HTTPException, Request
from pydantic import BaseModel, ConfigDict, Field, ValidationError
from typing import Literal

router = APIRouter()
BASE = "https://api.paxsenix.org"
MAX_BYTES = 2_000_000
_calls = deque()
_per_ip = deque()

class PaxLookup(BaseModel):
    model_config = ConfigDict(extra="forbid")
    provider: Literal["apple", "spotify", "musixmatch"]
    title: str = Field(min_length=1, max_length=160)
    artist: str = Field(min_length=1, max_length=160)
    album: str = Field(default="", max_length=160)
    duration: int = Field(ge=1, le=36000)

def _normal(value):
    return "".join(c for c in value.casefold() if c.isalnum()) if isinstance(value, str) else ""

def _names(value):
    if isinstance(value, str):
        return [value]
    if isinstance(value, dict):
        return [value.get("name", "")]
    if isinstance(value, list):
        return [n for item in value for n in _names(item)]
    return []

def _walk(node, depth=0):
    if depth > 8:
        return
    if isinstance(node, dict):
        yield node
        for child in node.values():
            if isinstance(child, (dict, list)):
                yield from _walk(child, depth + 1)
    elif isinstance(node, list):
        for child in node[:100]:
            yield from _walk(child, depth + 1)

def _match_track(payload, query, *, canvas=False):
    matches = {}
    album_matches = {}
    for row in _walk(payload):
        meta = row.get("attributes", row)
        if not isinstance(meta, dict):
            continue
        title = meta.get("name") or meta.get("title") or meta.get("trackName") or meta.get("track_name")
        if _normal(title) != _normal(query.title):
            continue
        artists = _names(meta.get("artistName") or meta.get("artist_name") or meta.get("artists") or meta.get("artist"))
        expected = _normal(query.artist if canvas else
                           re.split(r",| & | feat\.? | featuring ", query.artist, maxsplit=1, flags=re.I)[0])
        if not expected or expected not in {_normal(n) for n in artists}:
            continue
        album = meta.get("albumName") or meta.get("album_name") or meta.get("album")
        if isinstance(album, dict):
            album = album.get("name")
        album_matches_query = bool(query.album and isinstance(album, str) and
                                   _normal(album) == _normal(query.album))
        if not canvas and query.album and isinstance(album, str) and not album_matches_query:
            continue
        length = meta.get("durationInMillis") or meta.get("duration_ms") or meta.get("durationMs")
        try:
            seconds = float(length) / 1000 if length is not None else float(meta.get("duration") or meta.get("track_length") or 0)
        except (TypeError, ValueError):
            continue
        if not 0 < seconds or abs(seconds - query.duration) > 2:
            continue
        track_id = str(row.get("id") or meta.get("id") or row.get("trackId") or meta.get("track_id") or "")
        pattern = r"[0-9]{1,20}" if query.provider in ("apple", "musixmatch") else r"[A-Za-z0-9]{22}"
        if re.fullmatch(pattern, track_id):
            matches[track_id] = (abs(seconds - query.duration), track_id)
            if album_matches_query:
                album_matches[track_id] = matches[track_id]
    # Cross-catalog releases sometimes have different album labels. Canvas may
    # use a single exact title, artist and duration match; a matching album
    # takes precedence and ambiguity is never resolved by guessing.
    if canvas and album_matches:
        matches = album_matches
    if len(matches) != 1:
        return None
    return next(iter(matches))

def _reserve(ip):
    now = monotonic()
    while _calls and now - _calls[0] >= 86400:
        _calls.popleft()
    while _per_ip and now - _per_ip[0][0] >= 60:
        _per_ip.popleft()
    # This bounds shared-key spending. Hosting/provider quota may be lower.
    if len(_calls) >= 500 or len(_per_ip) >= 40 or sum(host == ip for _, host in _per_ip) >= 6:
        raise HTTPException(429, "Lyrics budget reached", headers={"Retry-After": "60"})
    _calls.append(now)
    _per_ip.append((now, ip))

async def _upstream(client, path, params, ip):
    _reserve(ip)
    async with client.stream("GET", BASE + path, params=params) as response:
        if response.status_code == 404:
            return None
        if response.status_code == 429:
            raise HTTPException(429, "Lyrics provider rate limited")
        if response.status_code in (401, 403):
            raise HTTPException(503, "Lyrics provider unavailable")
        if response.status_code != 200:
            raise HTTPException(502, "Lyrics provider unavailable")
        raw = bytearray()
        async for part in response.aiter_bytes():
            raw.extend(part)
            if len(raw) > MAX_BYTES:
                raise HTTPException(502, "Invalid lyrics response")
    try:
        return json.loads(raw)
    except (ValueError, UnicodeError):
        return raw.decode("utf-8", errors="replace")

def _timed_document(payload):
    # Accept only actual timed data; never manufacture timestamps.
    def timed(text):
        return isinstance(text, str) and (
            ("<tt" in text and "begin=" in text)
            or re.search(r"\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\]", text)
        )
    if timed(payload):
        return payload
    for row in _walk(payload):
        for key in ("ttml", "richSyncLyrics", "syncedLyrics", "synced_lyrics", "lrc", "lyrics", "lyric", "content"):
            value = row.get(key)
            if timed(value):
                return value
        for key in ("lines", "lyrics", "content"):
            values = row.get(key)
            if not isinstance(values, list):
                continue
            result = []
            for line in values:
                if not isinstance(line, dict):
                    continue
                start = line.get("startTimeMs", line.get("startTimeMilliseconds", line.get("time")))
                text = line.get("words", line.get("text"))
                try:
                    ms = int(start)
                except (ValueError, TypeError):
                    continue
                if not isinstance(text, str) or not text.strip() or ms < 0:
                    continue
                result.append((ms, text.replace("\n", " ").replace("\r", " ")))
            if result:
                return "\n".join(f"[{ms//60000:02}:{ms//1000%60:02}.{ms%1000:03}]{line}" for ms, line in sorted(result))
    return None

@router.post("/v1/lyrics/paxsenix")
async def lyrics(request: Request):
    key = os.environ.get("PAXSENIX_API_KEY", "").strip()
    if not key:
        raise HTTPException(503, "Lyrics provider not configured")
    body = bytearray()
    async for chunk in request.stream():
        body.extend(chunk)
        if len(body) > 4096:
            raise HTTPException(413, "Request too large")
    try:
        query = PaxLookup.model_validate_json(body)
    except ValidationError:
        raise HTTPException(422, "Invalid lyrics query") from None
    ip = request.client.host if request.client else ""
    try:
        async def fetch():
            async with httpx.AsyncClient(headers={"Authorization": "Bearer " + key, "Accept": "application/json"}, timeout=3, follow_redirects=False, trust_env=False) as client:
                match = "recording"
                if query.provider == "musixmatch":
                    data = await _upstream(client, "/lyrics/musixmatch", {"t": query.title, "a": query.artist, "d": str(query.duration)}, ip)
                    match = "query"
                    if not _timed_document(data):
                        catalog = await _upstream(client, "/musixmatch/search", {"q": query.title + " " + query.artist, "limit": 10}, ip)
                        track_id = _match_track(catalog, query)
                        if track_id is None:
                            raise HTTPException(404, "No verified recording")
                        data = await _upstream(client, "/musixmatch/tracks/" + track_id + "/lyrics", {}, ip)
                        match = "recording"
                else:
                    domain = "apple-music" if query.provider == "apple" else "spotify"
                    catalog = await _upstream(client, "/" + domain + "/search", {"q": query.title + " " + query.artist}, ip)
                    track_id = _match_track(catalog, query)
                    if track_id is None:
                        raise HTTPException(404, "No verified recording")
                    path = "/lyrics/applemusic" if query.provider == "apple" else "/lyrics/spotify"
                    data = await _upstream(client, path, {"id": track_id}, ip)
                document = _timed_document(data)
                if not document:
                    raise HTTPException(404, "No synchronized lyrics")
                return {"document": document, "match": match}
        return await asyncio.wait_for(fetch(), timeout=3.5)
    except (asyncio.TimeoutError, httpx.TimeoutException):
        raise HTTPException(504, "Lyrics lookup timed out") from None
    except httpx.HTTPError:
        raise HTTPException(502, "Lyrics provider unavailable") from None


@router.post("/v1/artwork/paxsenix/canvas")
async def canvas(request: Request):
    key = os.environ.get("PAXSENIX_API_KEY", "").strip()
    if not key:
        raise HTTPException(503, "Canvas provider not configured")
    body = bytearray()
    async for chunk in request.stream():
        body.extend(chunk)
        if len(body) > 4096:
            raise HTTPException(413, "Request too large")
    try:
        query = PaxLookup.model_validate_json(body)
    except ValidationError:
        raise HTTPException(422, "Invalid Canvas query") from None
    if query.provider != "spotify":
        raise HTTPException(422, "Invalid Canvas provider")
    ip = request.client.host if request.client else ""
    async def fetch():
        async with httpx.AsyncClient(headers={"Authorization": "Bearer " + key, "Accept": "application/json"}, timeout=3, follow_redirects=False, trust_env=False) as client:
            catalog = await _upstream(client, "/spotify/search", {"q": query.title + " " + query.artist}, ip)
            track_id = _match_track(catalog, query, canvas=True)
            if track_id is None:
                raise HTTPException(404, "No verified recording")
            data = await _upstream(client, "/spotify/canvas", {"id": track_id}, ip)
            url = _canvas_url(data, track_id)
            if not url:
                raise HTTPException(404, "No matching Canvas")
            return {"canvasUrl": url, "trackUri": "spotify:track:" + track_id}
    try:
        return await asyncio.wait_for(fetch(), timeout=4)
    except (asyncio.TimeoutError, httpx.TimeoutException):
        raise HTTPException(504, "Canvas lookup timed out") from None
    except httpx.HTTPError:
        raise HTTPException(502, "Canvas provider unavailable") from None

def _canvas_url(payload, track_id):
    from urllib.parse import urlsplit
    for row in _walk(payload):
        url = row.get("canvasUrl")
        if row.get("trackUri") != "spotify:track:" + track_id or not isinstance(url, str):
            continue
        try:
            uri = urlsplit(url)
            if uri.scheme == "https" and uri.hostname == "canvaz.scdn.co" and uri.port in (None, 443) and not uri.username and uri.path.endswith(".mp4"):
                return url
        except ValueError:
            continue
    return None
