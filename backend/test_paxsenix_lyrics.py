"""Synthetic fixtures only; no network or live lyrics requests."""
import unittest
from paxsenix_lyrics import PaxLookup, _match_track, _timed_document

class PaxLyricsTests(unittest.TestCase):
    def test_apple_recording_match(self):
        query = PaxLookup(provider="apple", title="Clouds", artist="Cloud artist", album="Sky", duration=172)
        candidate = {"id":"42", "attributes":{"name":"Clouds","artistName":"Cloud artist","albumName":"Sky","durationInMillis":172000}}
        self.assertEqual(_match_track({"results":{"songs":{"data":[candidate]}}},query),"42")
        self.assertIsNone(_match_track({"data":[candidate, dict(candidate,id="43")]},query))
        candidate["attributes"]["durationInMillis"]=190000
        self.assertIsNone(_match_track({"data":[candidate]},query))

    def test_spotify_recording_match(self):
        query = PaxLookup(provider="spotify", title="Clouds", artist="Cloud artist", duration=172)
        song = {"id":"abcdefghijklmnopqrstuv","name":"Clouds","artists":[{"name":"Cloud artist"}],"duration_ms":172000}
        self.assertEqual(_match_track({"tracks":{"items":[song]}},query),song["id"])
        song["artists"]=[{"name":"Another artist"}]
        self.assertIsNone(_match_track({"tracks":{"items":[song]}},query))

    def test_only_actual_timing(self):
        self.assertIsNone(_timed_document({"lyrics":"Synthetic line"}))
        self.assertEqual(_timed_document({"syncedLyrics":"[00:01.20]Synthetic line"}),"[00:01.20]Synthetic line")
        self.assertEqual(_timed_document({"lyrics":{"lines":[{"startTimeMs":"1200","words":"Synthetic line"}]}}),"[00:01.200]Synthetic line")
        self.assertIsNone(_timed_document({"lyrics":{"lines":[{"words":"Synthetic line"}]}}))

if __name__ == "__main__":
    unittest.main()
