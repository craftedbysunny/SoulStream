// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
package com.soulstream.app.automix;
import java.io.*;
import java.nio.*;
/** Original engine output encoding: stereo WAV PCM24, little-endian,
 * capped by the original renderer. No audio is persisted outside caller cache. */
public final class OriginalMixWave {
 private OriginalMixWave(){}
 public static void write(File path,OriginalTransitionEngine.Result r,DemucsWindowSeparator.CancellationCheck canceled)throws IOException{
  if(r.frames<1||r.frames>Integer.MAX_VALUE/6||r.pcm.capacity()!=r.frames*2)throw new IOException("Invalid original mix");
  try(BufferedOutputStream out=new BufferedOutputStream(new FileOutputStream(path))){
   ByteBuffer header=ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN);
   header.put(new byte[]{'R','I','F','F'}).putInt(36+r.frames*6).put(new byte[]{'W','A','V','E','f','m','t',' '}).putInt(16).putShort((short)1).putShort((short)2).putInt(44100).putInt(44100*6).putShort((short)6).putShort((short)24).put(new byte[]{'d','a','t','a'}).putInt(r.frames*6);
   out.write(header.array());byte[] buf=new byte[6144];int p=0;
   for(int i=0;i<r.frames;i++){if((i&4095)==0&&canceled.canceled())throw new IOException("Original mix canceled");
    for(int c=0;c<2;c++){double value=r.pcm.get(c*r.frames+i);if(!Double.isFinite(value))throw new IOException("Nonfinite original mix");
     int sample=(int)Math.floor(Math.max(-1,Math.min(8388607.0/8388608,value))*8388608.0);
     buf[p++]=(byte)sample;buf[p++]=(byte)(sample>>8);buf[p++]=(byte)(sample>>16);
    }if(p==buf.length){out.write(buf);p=0;}
   }if(p>0)out.write(buf,0,p);
  }
 }
}
