// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
package com.soulstream.app.automix;
import java.nio.*;
/** Only native DSP primitives proved against the original engine. */
public final class AutoMixNative {
 static { System.loadLibrary("automix_native"); }
 private AutoMixNative() {}
 public static native int demucsStft(FloatBuffer wave,int channels,long frames,int fft,FloatBuffer spectrum);
 public static native int demucsIstft(FloatBuffer spectrum,int channels,long frames,int fft,FloatBuffer wave);
 public static native long cueWindowCount(long columns);
 public static native int cueMelRgb(FloatBuffer mono,long samples,FloatBuffer mel,FloatBuffer hann,ByteBuffer viridis,ByteBuffer rgb);
 public static native int cueWindow(ByteBuffer rgb,long columns,long index,FloatBuffer mean,FloatBuffer std,FloatBuffer chw,LongBuffer border);
 public static native int cuePeaks(FloatBuffer logits,FloatBuffer predBoxes,LongBuffer borders,int windows,int queries,float sensitivity,int radius,DoubleBuffer outSeconds);
 public static native int rubberbandR3(FloatBuffer input,int channels,int sampleRate,long frames,LongBuffer from,LongBuffer to,int points,long targetFrames,FloatBuffer output,LongBuffer written);

 public static native int onsetStrength(FloatBuffer mono,long n,int hop,FloatBuffer mel,FloatBuffer hann,FloatBuffer out);
 public static native int tempoCandidates(FloatBuffer onset,int n,int sr,DoubleBuffer bpm,DoubleBuffer scores);
 public static native int selectTempoPair(DoubleBuffer b1,DoubleBuffer s1,int n1,DoubleBuffer b2,DoubleBuffer s2,int n2,DoubleBuffer out);
 public static native int trackBeats(FloatBuffer onset,int n,int sr,int hop,double bpm,boolean trim,LongBuffer out);
 public static native int chooseCue(DoubleBuffer candidates,int nc,DoubleBuffer beats,int nb,double duration,double bpm,boolean outgoing,DoubleBuffer out);
 public static native int regularPulse(FloatBuffer onset,int n,double bpm,DoubleBuffer out);
 public static native int drumPulse(FloatBuffer onset,int n,double bpm,DoubleBuffer out);
 public static native int extendGrid(LongBuffer tracked,int n,double duration,double bpm,DoubleBuffer out,int cap);
 public static native int stemWindow(long n,double start,LongBuffer out);
 public static native int compositeStems(FloatBuffer source,long n,FloatBuffer generated,long first,long last,FloatBuffer out);
 public static native int integratedLoudness(FloatBuffer stereo,long n,DoubleBuffer out);
 public static native int outgoingTiming(DoubleBuffer beats,int nb,FloatBuffer vocal,long n,double cue,double period,double micro,DoubleBuffer out);
 public static native int refineIncoming(DoubleBuffer beats,int nb,FloatBuffer drums,FloatBuffer bass,long n,DoubleBuffer cand,int nc,double cue,double original,int pulse,double period,double micro,DoubleBuffer out,DoubleBuffer ranked);
 public static native int tempoMap(DoubleBuffer beats,int nb,double cue,int pulse,DoubleBuffer offsets,double target,double outBpm,double inBpm,double period,long n,DoubleBuffer src,DoubleBuffer tgt,DoubleBuffer release,LongBuffer keys,DoubleBuffer meta);
 public static native int fillMap(DoubleBuffer inSrc,DoubleBuffer inTgt,int count,DoubleBuffer release,double endT,double endS,double outPeriod,double inPeriod,double target,double duration,DoubleBuffer src,DoubleBuffer tgt,LongBuffer keys,DoubleBuffer matched,int maxMatched,DoubleBuffer meta);
 public static native int vocalHandoff(FloatBuffer vocal,long n,double quiet,DoubleBuffer out);
 public static native int nextVocalLine(FloatBuffer vocal,long n,double release,DoubleBuffer out);
 public static native int vocalReveal(double release,double line,DoubleBuffer out);
 public static native int cueSyncVocal(FloatBuffer in,long ni,FloatBuffer out,long no,double cue,double start,double end,double outCue,double quiet,double rate,DoubleBuffer result);
 public static native int transitionMix(FloatBuffer out,FloatBuffer in,FloatBuffer outStems,FloatBuffer inStems,int n,DoubleBuffer targets,double cue,double vs,double ve,double fill,boolean sync,double ins,double ine,FloatBuffer result,FloatBuffer curve);
 public static native int suppressProjection(FloatBuffer instrumental,FloatBuffer vocal,int n,int first,int last,double threshold);
 public static native int suffixMix(FloatBuffer suffix,FloatBuffer vocal,FloatBuffer raw,FloatBuffer match,int n,double end,double line,double start,double fadeEnd,double gain,double fill,boolean sync);
 public static ByteBuffer bytes(int n){if(n<0)throw new IllegalArgumentException("Negative size");return ByteBuffer.allocateDirect(n).order(ByteOrder.nativeOrder());}
 public static LongBuffer longs(int n){if(n<0||n>Integer.MAX_VALUE/8)throw new IllegalArgumentException("Invalid size");return bytes(n*8).asLongBuffer();}
 public static DoubleBuffer doubles(int n){if(n<0||n>Integer.MAX_VALUE/8)throw new IllegalArgumentException("Invalid size");return bytes(n*8).asDoubleBuffer();}
}
