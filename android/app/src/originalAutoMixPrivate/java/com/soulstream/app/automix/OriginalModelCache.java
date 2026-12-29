// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
package com.soulstream.app.automix;

import java.io.*;
import java.nio.*;
import java.nio.channels.FileChannel;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.CancellationException;

/** The original engine's prepare-then-render reuse, bounded for phone storage.
 * Key = exact input PCM bytes plus pinned model/preprocessing revision.
 * Only app-private source-derived cache; no network. */
public final class OriginalModelCache implements OriginalTransitionEngine.ModelPort,AutoCloseable {
 private final OriginalTransitionEngine.ModelPort model;
 private final File directory;
 private final long limit;
 private final String cueRevision,stemRevision;
 public OriginalModelCache(OriginalAutoMixModels original,File directory,long limit,String cueRevision,String stemRevision) {
  this(new OriginalTransitionEngine.ModelPort(){
   public double[] detectCues(FloatBuffer a,DemucsWindowSeparator.CancellationCheck c)throws Exception{return original.detectCues(a,c);}
   public FloatBuffer separateWindow(FloatBuffer a,int n,DemucsWindowSeparator.CancellationCheck c)throws Exception{return original.separateWindow(a,n,c);}
   public void close()throws Exception{original.close();}
  },directory,limit,cueRevision,stemRevision);
 }
 OriginalModelCache(OriginalTransitionEngine.ModelPort model,File directory,long limit,String cueRevision,String stemRevision) {
  this.model=Objects.requireNonNull(model);this.directory=Objects.requireNonNull(directory);
  this.limit=Math.max(0,Math.min(limit,512L*1024*1024));this.cueRevision=cueRevision;this.stemRevision=stemRevision;directory.mkdirs();
 }
 private static void check(DemucsWindowSeparator.CancellationCheck c){if(c.canceled())throw new CancellationException();}
 private static String hex(byte[] a){StringBuilder s=new StringBuilder();for(byte x:a)s.append(String.format(Locale.ROOT,"%02x",x&255));return s.toString();}
 private String key(FloatBuffer a,String revision,DemucsWindowSeparator.CancellationCheck c)throws Exception{
  MessageDigest d=MessageDigest.getInstance("SHA-256");d.update(revision.getBytes(java.nio.charset.StandardCharsets.UTF_8));ByteBuffer b=ByteBuffer.allocate(65536).order(ByteOrder.LITTLE_ENDIAN);
  for(int i=0;i<a.capacity();i++){if((i&16383)==0)check(c);b.putFloat(a.get(i));if(!b.hasRemaining()){d.update(b.array());b.clear();}}
  if(b.position()>0)d.update(b.array(),0,b.position());return hex(d.digest());
 }
 private static byte[] digest(File p,long expected,DemucsWindowSeparator.CancellationCheck c)throws Exception{
  MessageDigest d=MessageDigest.getInstance("SHA-256");try(InputStream in=new BufferedInputStream(new FileInputStream(p))){byte[] b=new byte[65536];long left=expected;while(left>0){check(c);int n=in.read(b,0,(int)Math.min(left,b.length));if(n<0)throw new EOFException();d.update(b,0,n);left-=n;}byte[] tail=new byte[32];new DataInputStream(in).readFully(tail);if(in.read()!=-1||!MessageDigest.isEqual(tail,d.digest()))throw new IOException("Invalid cached model artifact");return tail;}
 }
 private void trim(File preserve){
  File[] entries=directory.listFiles((dir,name)->name.matches("[0-9a-f]{64}\\.(cue|stem)"));if(entries==null)return;
  Arrays.sort(entries,Comparator.comparingLong(File::lastModified));long size=0;for(File f:entries)size+=f.length();
  for(File f:entries)if(size>limit&&!f.equals(preserve)){long n=f.length();if(f.delete())size-=n;}
 }
 private void write(File file,FloatBuffer data,DemucsWindowSeparator.CancellationCheck c)throws Exception{
  long size=4L*data.capacity();if(size+32>limit)return;File tmp=File.createTempFile("original-", ".tmp",directory);
  try{MessageDigest d=MessageDigest.getInstance("SHA-256");ByteBuffer b=ByteBuffer.allocate(65536).order(ByteOrder.LITTLE_ENDIAN);try(OutputStream out=new BufferedOutputStream(new FileOutputStream(tmp))){
   for(int i=0;i<data.capacity();i++){if((i&16383)==0)check(c);b.putFloat(data.get(i));if(!b.hasRemaining()){out.write(b.array());d.update(b.array());b.clear();}}
   if(b.position()>0){out.write(b.array(),0,b.position());d.update(b.array(),0,b.position());}out.write(d.digest());
  }check(c);if(!tmp.renameTo(file))throw new IOException("Cache promotion failed");trim(file);
  }finally{tmp.delete();}
 }
 @Override public double[] detectCues(FloatBuffer pcm,DemucsWindowSeparator.CancellationCheck c)throws Exception{
  check(c);File f=new File(directory,key(pcm,"original-cue-v1:"+cueRevision,c)+".cue");
  if(f.isFile())try{long len=f.length()-32;if(len<0||len%8!=0||len>80000)throw new IOException("Cue cache shape");digest(f,len,c);try(RandomAccessFile a=new RandomAccessFile(f,"r")){byte[] raw=new byte[(int)len];a.readFully(raw);DoubleBuffer b=ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN).asDoubleBuffer();double[] result=new double[b.remaining()];b.get(result);f.setLastModified(System.currentTimeMillis());return result;}}catch(CancellationException x){throw x;}catch(Exception x){f.delete();}
  double[] result=model.detectCues(pcm,c);check(c);if(8L*result.length+32<=limit){File tmp=null;try{tmp=File.createTempFile("original-", ".tmp",directory);ByteBuffer buf=ByteBuffer.allocate(8*result.length).order(ByteOrder.LITTLE_ENDIAN);for(double x:result)buf.putDouble(x);try(OutputStream out=new FileOutputStream(tmp)){out.write(buf.array());out.write(MessageDigest.getInstance("SHA-256").digest(buf.array()));}check(c);if(tmp.renameTo(f))trim(f);}catch(CancellationException x){throw x;}catch(Exception ignored){}finally{if(tmp!=null)tmp.delete();}}
  return result;
 }
 @Override public FloatBuffer separateWindow(FloatBuffer pcm,int frames,DemucsWindowSeparator.CancellationCheck c)throws Exception{
  check(c);File file=new File(directory,key(pcm,"htdemucs-v3-window60-demucs4-shift1-overlap025-float32-rescale:"+stemRevision,c)+".stem");
  long size=frames*32L;if(file.isFile())try{if(file.length()!=size+32)throw new IOException("Stem cache shape");digest(file,size,c);try(RandomAccessFile f=new RandomAccessFile(file,"r")){FloatBuffer hit=f.getChannel().map(FileChannel.MapMode.READ_ONLY,0,size).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer();file.setLastModified(System.currentTimeMillis());return hit;}}catch(CancellationException x){throw x;}catch(Exception x){file.delete();}
  FloatBuffer result=model.separateWindow(pcm,frames,c);check(c);try{write(file,result,c);}catch(CancellationException x){throw x;}catch(Exception ignored){}
  return result;
 }
 @Override public void close()throws Exception{model.close();}
}
