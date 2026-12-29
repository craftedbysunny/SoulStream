// Original AutoMix native/Android translation component, separately LGPL-2.1.
// Based on VertexSelection/automix-engine, revision b2d4df969e4d999905145cb17bc48b137b666b8b.
// Original copyright remains with the respective upstream copyright holders.
// Modified for Android interoperability: Dec 29, 2026.
// License text: docs/original_automix/COPYING.LGPL-2.1; provenance and dependency terms in README.md.
#include <jni.h>
#include <cstdint>
extern "C" int automix_decode_local(const char*,const char*,const char*,int64_t*);
extern "C" JNIEXPORT jint JNICALL Java_com_soulstream_app_automix_OriginalMediaDecode_decodeLocal(JNIEnv* e,jclass,jstring src,jstring stereo,jstring mono,jobject frames){
 if(!src||!stereo||!mono||!frames||e->GetDirectBufferCapacity(frames)<2)return -100;
 struct Utf{JNIEnv* e;jstring s;const char* v;Utf(JNIEnv* env,jstring str):e(env),s(str),v(e->GetStringUTFChars(str,nullptr)){}~Utf(){if(v)e->ReleaseStringUTFChars(s,v);}};
 Utf a(e,src),b(e,stereo),c(e,mono);auto n=static_cast<int64_t*>(e->GetDirectBufferAddress(frames));if(!a.v||!b.v||!c.v||!n)return -100;return automix_decode_local(a.v,b.v,c.v,n);
}
