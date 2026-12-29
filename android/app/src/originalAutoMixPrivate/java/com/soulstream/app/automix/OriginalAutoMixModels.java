// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
package com.soulstream.app.automix;

import ai.onnxruntime.*;
import java.io.*;
import java.nio.*;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.CancellationException;
import java.security.SecureRandom;

/** CPU path for the original pinned, checksum-verified trained CUE-DETR and
 * HTDemucs model exports. Performed on one background worker, not the audio
 * callback. This is the inference portion of the upstream engine port, not
 * a full transition renderer. No network or media acquisition is performed. */
public final class OriginalAutoMixModels implements AutoCloseable {
 private static final int CUE_WIDTH=355,CUE_HEIGHT=128,CUE_QUERIES=100,MEL_FFT_BINS=1025;
 private static final int TABLE_BYTES=8+4*(CUE_HEIGHT*MEL_FFT_BINS+2048+6)+256*3;
 private final OrtEnvironment env=OrtEnvironment.getEnvironment();
 private final File cueFile,demucsFile;
 private final String cueHash,demucsHash;
 private final int threads;
 private final FloatBuffer mel,hann,mean,std;
 private final ByteBuffer viridis;
 private OrtSession cue,demucs;
 private int segment,fft,bins,steps;
 public OriginalAutoMixModels(File cue, String cueSha, File demucs, String demucsSha,
                              File tables, String tablesSha,int threads)throws Exception{
  this.cueFile=cue;this.demucsFile=demucs;this.cueHash=cueSha;this.demucsHash=demucsSha;
  if(threads<1||threads>Runtime.getRuntime().availableProcessors())throw new IllegalArgumentException("Thread count exceeds device budget");this.threads=threads;
  checkHash(tables,tablesSha);if(tables.length()!=TABLE_BYTES)throw new IOException("Wrong original preprocessing table size");
  byte[] raw=new byte[TABLE_BYTES];try(DataInputStream in=new DataInputStream(new FileInputStream(tables))){in.readFully(raw);}
  ByteBuffer input=ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN);
  if(input.get()!='A'||input.get()!='M'||input.get()!='C'||input.get()!='T'||input.getInt()!=1)throw new IOException("Original table header mismatch");
  mel=floats(input,CUE_HEIGHT*MEL_FFT_BINS);hann=floats(input,2048);mean=floats(input,3);std=floats(input,3);viridis=AutoMixNative.bytes(256*3);for(int i=0;i<viridis.capacity();i++)viridis.put(i,input.get());
 }
 private static FloatBuffer floats(ByteBuffer in,int n){FloatBuffer out=DemucsWindowSeparator.direct(n);for(int i=0;i<n;i++)out.put(i,in.getFloat());return out;}
 private static void checkHash(File path,String want)throws Exception{
  if(want==null||!want.matches("[a-fA-F0-9]{64}")||!path.isFile())throw new IOException("Required original model artifact missing or checksum invalid");
  MessageDigest md=MessageDigest.getInstance("SHA-256");byte[] b=new byte[1024*1024];try(InputStream in=new BufferedInputStream(new FileInputStream(path))){int n;while((n=in.read(b))!=-1)md.update(b,0,n);}StringBuilder actual=new StringBuilder();for(byte v:md.digest())actual.append(String.format(Locale.ROOT,"%02x",v&0xff));if(!actual.toString().equalsIgnoreCase(want))throw new IOException("Original model checksum mismatch: "+path.getName());
 }
 private OrtSession session(File f,String sha)throws Exception{
  checkHash(f,sha);try(OrtSession.SessionOptions options=new OrtSession.SessionOptions()){
   options.setIntraOpNumThreads(threads);options.setInterOpNumThreads(1);options.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT);
   return env.createSession(f.getAbsolutePath(),options);
  }
 }
 private static long[] shape(Map<String,NodeInfo> infos,String key){NodeInfo n=infos.get(key);if(n==null||!(n.getInfo() instanceof TensorInfo))throw new IllegalArgumentException("Missing model tensor "+key);TensorInfo t=(TensorInfo)n.getInfo();if(t.type!=OnnxJavaType.FLOAT)throw new IllegalArgumentException("Wrong precision for original model tensor "+key);return t.getShape();}
 private static void requireShape(long[] actual,long... expected){if(!Arrays.equals(actual,expected))throw new IllegalArgumentException("Unexpected original model tensor shape "+Arrays.toString(actual));}
 private static FloatBuffer result(OrtSession.Result r,String name){OnnxValue v=r.get(name).orElseThrow(()->new IllegalArgumentException("Missing model output "+name));if(!(v instanceof OnnxTensor))throw new IllegalArgumentException("Non-tensor "+name);return ((OnnxTensor)v).getFloatBuffer();}
 private static void cancel(DemucsWindowSeparator.CancellationCheck c){if(c.canceled())throw new CancellationException();}
 private static void status(int s,String name){if(s!=0)throw new IllegalStateException(name+" failed ("+s+")");}
 private void openCue()throws Exception{
  if(cue!=null)return;closeDemucs();OrtSession s=session(cueFile,cueHash);
  try{requireShape(shape(s.getInputInfo(),"pixel_values"),1,3,CUE_HEIGHT,CUE_WIDTH);requireShape(shape(s.getOutputInfo(),"logits"),1,CUE_QUERIES,2);requireShape(shape(s.getOutputInfo(),"pred_boxes"),1,CUE_QUERIES,4);cue=s;}catch(Exception e){s.close();throw e;}
 }
 private void openDemucs()throws Exception{
  if(demucs!=null)return;closeCue();OrtSession s=session(demucsFile,demucsHash);
  try{long[] wave=shape(s.getInputInfo(),"waveform"),spec=shape(s.getInputInfo(),"spectrum_real_channels");if(wave.length!=3||wave[2]<2||wave[2]>441000||spec.length!=4||spec[2]<4||spec[2]>4096)throw new IllegalArgumentException("Demucs segment shape");segment=(int)wave[2];bins=(int)spec[2];fft=bins*2;steps=(segment+fft/4-1)/(fft/4);requireShape(wave,1,2,segment);requireShape(spec,1,4,bins,steps);requireShape(shape(s.getOutputInfo(),"predicted_spectrum_real_channels"),1,4,4,bins,steps);requireShape(shape(s.getOutputInfo(),"time_branch"),1,4,2,segment);demucs=s;}catch(Exception e){s.close();throw e;}
 }
 private void closeCue()throws OrtException{if(cue!=null){cue.close();cue=null;}}
 private void closeDemucs()throws OrtException{if(demucs!=null){demucs.close();demucs=null;}}
 /** Input is already decoded authorized mono PCM at exactly 22050 Hz. */
 public synchronized double[] detectCues(FloatBuffer mono,DemucsWindowSeparator.CancellationCheck canceled)throws Exception{
  cancel(canceled);if(!mono.isDirect()||mono.capacity()<512*89||mono.capacity()>22050*3600)throw new IllegalArgumentException("Invalid original cue input duration/buffer");openCue();long samples=mono.capacity(),columns=1+samples/512,windowsL=AutoMixNative.cueWindowCount(columns);if(windowsL<=0||windowsL>10000L||columns>Integer.MAX_VALUE/(128*3))throw new IllegalArgumentException("Unsupported cue frame count");int windows=(int)windowsL;
  ByteBuffer rgb=AutoMixNative.bytes((int)columns*128*3);status(AutoMixNative.cueMelRgb(mono,samples,mel,hann,viridis,rgb),"Original mel image");
  FloatBuffer chw=DemucsWindowSeparator.direct(3*CUE_HEIGHT*CUE_WIDTH),logits=DemucsWindowSeparator.direct(windows*CUE_QUERIES*2),boxes=DemucsWindowSeparator.direct(windows*CUE_QUERIES*4);LongBuffer borders=AutoMixNative.longs(windows),border=AutoMixNative.longs(1);
  for(int i=0;i<windows;i++){
   cancel(canceled);status(AutoMixNative.cueWindow(rgb,columns,i,mean,std,chw,border),"Original cue window");borders.put(i,border.get(0));chw.position(0);
   try(OnnxTensor t=OnnxTensor.createTensor(env,chw,new long[]{1,3,CUE_HEIGHT,CUE_WIDTH});OrtSession.Result r=cue.run(Collections.singletonMap("pixel_values",t))){
    FloatBuffer l=result(r,"logits"),b=result(r,"pred_boxes");if(l.remaining()!=CUE_QUERIES*2||b.remaining()!=CUE_QUERIES*4)throw new IllegalStateException("Cue model output size");for(int k=0;k<CUE_QUERIES*2;k++)logits.put(i*CUE_QUERIES*2+k,l.get());for(int k=0;k<CUE_QUERIES*4;k++)boxes.put(i*CUE_QUERIES*4+k,b.get());
   }
  }
  cancel(canceled);DoubleBuffer times=AutoMixNative.doubles(windows*CUE_QUERIES);int n=AutoMixNative.cuePeaks(logits,boxes,borders,windows,CUE_QUERIES,.6f,32,times);if(n<0||n>times.capacity())throw new IllegalStateException("Original cue peak selection failed ("+n+")");double[] out=new double[n];for(int i=0;i<n;i++)out[i]=times.get(i);return out;
 }
 private FloatBuffer inferSegment(FloatBuffer pcm,int frames)throws Exception{
  if(frames!=segment||pcm.capacity()!=2*frames||!pcm.isDirect())throw new IllegalArgumentException("Invalid original HTDemucs model segment");
  FloatBuffer spec=DemucsWindowSeparator.direct(4*bins*steps);status(AutoMixNative.demucsStft(pcm,2,frames,fft,spec),"Original HTDemucs STFT");pcm.position(0);spec.position(0);
  try(OnnxTensor x=OnnxTensor.createTensor(env,pcm,new long[]{1,2,frames});OnnxTensor z=OnnxTensor.createTensor(env,spec,new long[]{1,4,bins,steps})){
   Map<String,OnnxTensor> inputs=new HashMap<>();inputs.put("waveform",x);inputs.put("spectrum_real_channels",z);
   try(OrtSession.Result r=demucs.run(inputs)){
    FloatBuffer pred=result(r,"predicted_spectrum_real_channels"),time=result(r,"time_branch");if(pred.remaining()!=16*bins*steps||time.remaining()!=8*frames)throw new IllegalStateException("Demucs output size mismatch");
    FloatBuffer directSpec=DemucsWindowSeparator.direct(pred.remaining());directSpec.put(pred).rewind();FloatBuffer out=DemucsWindowSeparator.direct(8*frames);
    status(AutoMixNative.demucsIstft(directSpec,8,frames,fft,out),"Original HTDemucs iSTFT");for(int i=0;i<out.capacity();i++)out.put(i,out.get(i)+time.get());return out;
   }
  }
 }
 /** Four stereo stems; expected decoded input is a cue-aware 44100 Hz stereo window. */
 public synchronized FloatBuffer separateWindow(FloatBuffer stereo,int frames,DemucsWindowSeparator.CancellationCheck canceled)throws Exception{
  return separateWindowWithShift(stereo,frames,new SecureRandom().nextInt(DemucsWindowSeparator.MAX_SHIFT+1),canceled);
 }
 synchronized FloatBuffer separateWindowWithShift(FloatBuffer stereo,int frames,int shift,DemucsWindowSeparator.CancellationCheck canceled)throws Exception{
  cancel(canceled);openDemucs();return DemucsWindowSeparator.separate(stereo,frames,segment,shift,this::inferSegment,canceled);
 }
 @Override public synchronized void close()throws OrtException{try{closeCue();}finally{closeDemucs();}}
}
