// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
package com.soulstream.app.automix;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.concurrent.CancellationException;

/** Faithful port of Demucs 4.0.1's separate.py normalization/clip and
 * apply.py TensorChunk, single random shift, 25% overlap triangular weighting.
 * The inference interface must run the ACTUAL exported htdemucs checkpoint;
 * it is not a synthesized or heuristic source separator.
 * Original Demucs copyright Meta Platforms, Inc. (MIT). */
public final class DemucsWindowSeparator {
    public static final int SAMPLE_RATE = 44100, MAX_SHIFT = SAMPLE_RATE/2, CHANNELS=2, STEMS=4;
    private DemucsWindowSeparator() {}
    public interface CancellationCheck { boolean canceled(); }
    public interface SegmentInference {
        FloatBuffer infer(FloatBuffer channelsFirstPadded, int frames) throws Exception;
    }
    public static FloatBuffer direct(int n) {
        if(n<0||n>Integer.MAX_VALUE/4)throw new IllegalArgumentException("Invalid buffer size");
        return ByteBuffer.allocateDirect(n*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
    }
    public static FloatBuffer separate(FloatBuffer waveform, int samples, int segment, int randomShift,
                                     SegmentInference inference, CancellationCheck canceled) throws Exception {
        if(samples<2||samples>SAMPLE_RATE*60||segment<2||segment>SAMPLE_RATE*10||randomShift<0||randomShift>MAX_SHIFT||waveform.capacity()!=samples*CHANNELS)throw new IllegalArgumentException("Invalid original separator window");
        double meanSum=0;for(int i=0;i<samples;i++)meanSum+=(waveform.get(i)+waveform.get(samples+i))*0.5f;
        float mean=(float)(meanSum/samples);double var=0;for(int i=0;i<samples;i++){double d=(waveform.get(i)+waveform.get(samples+i))*0.5f-mean;var+=d*d;}
        float std=(float)Math.sqrt(var/(samples-1));if((Float.isNaN(std)||Float.isInfinite(std))||std<1e-12f)throw new IllegalArgumentException("Silent/unusable source; preserve current playback");
        int baseLength=samples+2*MAX_SHIFT, shiftedLength=samples+MAX_SHIFT-randomShift;
        float[] base=new float[baseLength*CHANNELS];for(int c=0;c<CHANNELS;c++)for(int i=0;i<samples;i++)base[c*baseLength+MAX_SHIFT+i]=(waveform.get(c*samples+i)-mean)/std;
        FloatBuffer padded=direct(CHANNELS*segment);float[] aggregate=new float[STEMS*CHANNELS*shiftedLength], sumWeight=new float[shiftedLength];
        int stride=(int)(.75*segment);float maxWeight=(segment+1)/2;
        for(int offset=0;offset<shiftedLength;offset+=stride){
            if(canceled.canceled())throw new CancellationException();
            int chunk=Math.min(segment,shiftedLength-offset),left=(segment-chunk)/2,start=randomShift+offset-left;
            // TensorChunk.padded reads from the base tensor, including real
            // context across the chunk boundary, then pads outside that tensor.
            for(int c=0;c<CHANNELS;c++)for(int i=0;i<segment;i++){int k=start+i;padded.put(c*segment+i,k>=0&&k<baseLength?base[c*baseLength+k]:0f);}
            FloatBuffer stems=inference.infer(padded,segment);if(stems.capacity()!=STEMS*CHANNELS*segment)throw new IllegalArgumentException("HTDemucs output shape mismatch");
            for(int i=0;i<chunk;i++){
                float weight=Math.min(i+1,segment-i)/maxWeight;
                sumWeight[offset+i]+=weight;
                for(int stemChannel=0;stemChannel<STEMS*CHANNELS;stemChannel++)aggregate[stemChannel*shiftedLength+offset+i]+=weight*stems.get(stemChannel*segment+left+i);
            }
        }
        FloatBuffer out=direct(STEMS*CHANNELS*samples);int crop=MAX_SHIFT-randomShift;
        for(int s=0;s<STEMS;s++){
            float peak=0;
            for(int c=0;c<CHANNELS;c++)for(int i=0;i<samples;i++){
                int k=crop+i;if(k<0||k>=shiftedLength||sumWeight[k]<=0)throw new IllegalStateException("Original overlap dB denominator is zero");
                float value=aggregate[(s*CHANNELS+c)*shiftedLength+k]/sumWeight[k]*std+mean;
                if((Float.isNaN(value)||Float.isInfinite(value)))throw new IllegalStateException("Original model returned nonfinite samples");
                out.put((s*CHANNELS+c)*samples+i,value);peak=Math.max(peak,Math.abs(value));
            }
            // demucs.audio.prevent_clip mode=rescale, default CLI --float32.
            float scale=Math.max(1.01f*peak,1f);if(scale>1f)for(int c=0;c<CHANNELS;c++)for(int i=0;i<samples;i++){int k=(s*CHANNELS+c)*samples+i;out.put(k,out.get(k)/scale);}
        }
        return out;
    }
}
