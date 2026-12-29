// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
package com.soulstream.app.automix;
import java.io.*;
import java.nio.*;
import java.nio.channels.FileChannel;
/** Only app-private, already-authorized file inputs. No network fetching. */
public final class OriginalMediaDecode {
 static {System.loadLibrary("automix_decode");}
 private OriginalMediaDecode(){}
 private static native int decodeLocal(String source,String stereo,String mono,LongBuffer frames);
 public static OriginalTransitionEngine.Source decode(File source,File stereo,File mono)throws IOException{
  if(!source.isFile()||source.length()<=0||source.length()>400L*1024*1024)throw new IOException("Invalid local media input");
  LongBuffer frames=AutoMixNative.longs(2);int result=decodeLocal(source.getCanonicalPath(),stereo.getCanonicalPath(),mono.getCanonicalPath(),frames);
  if(result!=0)throw new IOException("Original local media decode failed: "+result);
  if(stereo.length()!=8L*frames.get(0)||mono.length()!=4L*frames.get(1))throw new IOException("PCM size mismatch");
  try(RandomAccessFile a=new RandomAccessFile(stereo,"r");RandomAccessFile b=new RandomAccessFile(mono,"r")){
   FloatBuffer f=a.getChannel().map(FileChannel.MapMode.READ_ONLY,0,a.length()).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer();
   FloatBuffer g=b.getChannel().map(FileChannel.MapMode.READ_ONLY,0,b.length()).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer();
   return new OriginalTransitionEngine.Source(f,g);
  }
 }
}
