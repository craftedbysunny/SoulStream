#version 460 core
#include <flutter/runtime_effect.glsl>
// FIRST FERRY    /    shore, atmosphere and their virtual reflection
precision highp float;
uniform vec2 u_size;
out vec4 colour;
uniform vec4 params0;
uniform vec4 params1;
uniform vec4 params2;
uniform vec4 params3;
uniform vec4 params4;
uniform vec4 params5;
uniform vec4 params6;
uniform vec4 params7;
uniform vec4 params8;
uniform vec4 params9;
uniform sampler2D u_karst;
uniform sampler2D u_banks;
uniform sampler2D u_diffuse;
uniform sampler2D u_boat;
uniform sampler2D u_shade;
uniform sampler2D u_mirror;
uniform sampler2D u_garden;
uniform sampler2D u_clouds;
uniform sampler2D u_wind;
uniform sampler2D u_lamp;
uniform sampler2D u_return;
uniform sampler2D u_arcs;
uniform sampler2D u_sun;
#define sec params0.x
#define elevation params0.y
#define afternoon params0.z
#define pan params0.w
#define cover params1.x
#define rain params1.y
#define fog params1.z
#define wind params1.w
#define storm params2.x
#define cold params2.y
#define song params2.z
#define drift params2.w
#define phrase params3.x
#define camera params3.y
#define level params3.z
#define still params3.w
#define snow params4.x
#define hot params4.y
#define wet params4.z
#define motion params4.w
#define energy params5.x
#define strike params5.y
#define variant params5.z
#define lunation params5.w
#define moonAlt params6.x
#define moonBearing params6.y
#define fishAge params6.z
#define flightAge params6.w
#define airX params7.x
#define airZ params7.y
#define windNow params7.z
#define longitudinal params7.w
#define sheet params8.x
#define cellY params8.y
#define forkSign params8.z
#define spanTime params8.w
#define solarWest params9.x
#define solarSouth params9.y
#define waveWind params9.z
#define migration params9.w
vec4 ferryWind(vec2 uv){return texture(u_wind,fract(uv));}
vec4 ferryClouds(vec2 uv){return texture(u_clouds,vec2(fract(uv.x),clamp(uv.y,0.,1.)));}
float moonPower,swell,frost,beamStrength;
vec3 skyWeights,incident;
vec2 advection;
const vec2 ratio=vec2(1.6,1.);
const float PI=3.14159265359;
const vec3 gold=vec3(1.,.454,.111);
const vec3 ice=vec3(.62,.82,1.);
const vec2 wick=vec2(.66345,.60065);
const vec2 glint=vec2(.66345,.84552);
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float S(float a,float b,float x){float v=sat((x-a)/(b-a));return v*v*(3.-2.*v);}
float gray(vec3 x){return dot(x,vec3(.22,.705,.075));}
float gauss(float x){return exp(-x*x);}
float local(vec2 p,float r){p*=ratio/r;return exp(-dot(p,p));}
float mist(vec2 p){return ferryWind(p).b;}
vec2 rg(vec2 p){return ferryWind(p/512.).rg-.5;}
vec2 seeds(vec2 id){return ferryWind((mod(id,512.)+.5)/512.).rg;}
vec3 rgb(vec4 v){return v.rgb/max(.0039,v.a);}
vec3 skyHigh,horizon,windTint,evening,litTint;
vec2 source,moon;
float day,amber,twilight,night,fadeSun,over,brume,pulse,stormLight,lantern,loSky;
void prepare(){
 day=S(-7.3,6.1,elevation);
 night=1.-S(-14.,-3.,elevation);
 twilight=gauss((elevation+5.)/4.5);
 over=S(.22,.99,cover);
 frost=cold*(1.-snow)*(1.-rain)*(1.-fog);
 brume=sat(fog*.82+rain*.19+snow*.169);
 amber=S(-6.3,1.1,elevation)*(1.-S(5.,24.,elevation));
 fadeSun=(1.-over*.98)*(1.-.903*brume);
 amber*=1.-.92*over;
 float dawn=1.-afternoon;
 float a=elevation;
 // Project the changing solar vector into the original valley opening.
 source=vec2(.421+.073*solarWest+.013*solarSouth,.417-.023*a);
 float high=S(8.,56.,a);
 skyWeights=vec3((1.-afternoon)*(1.-high),high,afternoon*(1.-high));
 beamStrength=fadeSun*S(-2.9,4.6,a)*(.62+.38*high);
 incident=mix(vec3(1.,.628,.33),vec3(.982,.987,1.),S(4.,34.,a));
 advection=vec2(drift,longitudinal);
 moon=vec2(moonBearing,.398-.266*sin(moonAlt*PI/180.));
 moonPower=night*S(-.8,5.,moonAlt)*(.5-.5*cos(lunation*2.*PI));
 swell=waveWind;
 skyHigh=mix(vec3(.031,.071,.173),vec3(.05,.369,.616),day);
 skyHigh=mix(skyHigh,vec3(.155,.166,.387),twilight*.79);
 skyHigh=mix(skyHigh,mix(vec3(.298,.418,.588),vec3(.193,.304,.519),afternoon),amber*.83);
 horizon=mix(vec3(.088,.252,.349),vec3(.971,.953,.903),day);
 evening=mix(vec3(1.,.618,.429),vec3(1.,.501,.249),afternoon);
 horizon=mix(horizon,vec3(.996,.527,.45),twilight*.79);
 horizon=mix(horizon,mix(vec3(1.,.765,.595),vec3(1.,.698,.373),afternoon),amber);
 windTint=mix(vec3(.094,.175,.252),vec3(.741,.839,.89),day)*mix(vec3(1.),vec3(.334,.416,.546),storm);
 skyHigh=mix(skyHigh,windTint*(.73-.28*storm),over*.98);
 horizon=mix(horizon,windTint*1.111,over);
 horizon=mix(horizon,vec3(1.,.834,.639),hot*day*.69);
 skyHigh=mix(skyHigh,vec3(.37,.629,.752),hot*day*.6);
 windTint*=1.-.263*rain*(1.-storm);
 float chill=cold*.61;
 skyHigh=mix(skyHigh,ice*(gray(skyHigh)+.114*day),chill);
 horizon=mix(horizon,vec3(.807,.895,1.)*gray(horizon)*1.09,chill);
 loSky=sat(1.-S(-5.,9.,elevation));
 // Energy is a single asymmetric envelope. The cloud, surfaces and lake share its origin.
 stormLight=storm*energy;
 litTint=mix(vec3(.17,.283,.416),vec3(1.063,1.067,.997),day);
 litTint=mix(litTint,vec3(.89,.51,.304),amber*.673)*mix(vec3(1.),vec3(.461,.56,.678),storm);
 litTint=mix(litTint,vec3(.63,.86,1.03)*(.29+.71*day),chill);
 pulse=song*(.55+.45*level);
 lantern=sat(.034+.835*loSky+.56*rain+.28*fog+.447*amber);
}
// Atmosphere is shaded once per pixel, including in the perturbed reflection ray.
// Signed visibility from the original mesh at east, overhead and west key angles.
float sunlight(vec2 uv,bool mirror){
 vec2 tap=vec2(uv.x,(uv.y+(mirror?1.:0.))*600./810.);
 return dot(texture(u_sun,tap).rgb,skyWeights);
}
float electric(vec2 uv,float radius){
 return stormLight*local((uv-vec2(strike,.292))*vec2(1.-.31*sheet,.65),radius);
}
vec3 firmament(vec2 p,out float spec,out float moonSpec){
 float h=sat((.51-p.y)*2.);
 float r=length((p-source)*ratio);
 float mr=length((p-moon)*ratio);
 float haze=pow(1.-h,1.46);
 vec3 sky=mix(skyHigh,horizon,haze);
 sky+=evening*(.291*amber+.155*twilight)*gauss((p.y-.305)/.142);
 sky+=mix(vec3(.78,.953,.99),evening,amber*.7)*fadeSun*.227*exp(-r*3.);
 float hazeRing=exp(-mr*6.)*.25*moonPower;
 sky+=vec3(.313,.61,.919)*hazeRing;
 float s=0.;
 vec2 field=p*vec2(127.,79.);
 vec2 id=floor(field);
 vec2 ra=seeds(id+19.);
 s=gauss(length(fract(field)-.135-ra*.71)/(.044+.063*ra.y))*
       S(.962,.999,ra.x)*(.61+.28*sin(sec*(.54+ra.x)+ra.y*61.));
 #ifndef COMPACT
 s+=gauss((mist(p*1.735)-.572)*4.)*.041*gauss((p.y+.46*p.x-.428)/.133);
 #endif
 sky+=s*ice*night*h;
 vec2 face=(p-moon)*ratio/.0156;
 float sphere=sqrt(max(0.,1.-dot(face,face)));
 float angle=lunation*2.*PI;
 float phase=S(-.075,.12,dot(vec3(face,sphere),vec3(.939*sin(angle),-.344*sin(angle),-cos(angle))));
 float basalt=.654+.39*mist(face*.447)+.14*mist(face*1.352);
 float moonDisk=(1.-S(.0149,.0164,mr))*(.083+phase*basalt*(.537+.367*sphere));
 sky+=vec3(.856,.899,.962)*(night*S(-.8,4.,moonAlt)*moonDisk+.13*moonPower*exp(-mr*23.));
 sky+=fadeSun*mix(vec3(.97,.787,.556),vec3(1.,.573,.166),afternoon)*exp(-r*9.)*(.44+.31*amber)*day;
 float whisp=mist(p*vec2(.426,1.53)-advection*vec2(.0021,.0018));
 sky+=S(.41,.815,whisp)*(.055+.14*amber)*mix(ice,evening,amber)*day*fadeSun;
 // The optical atlas comes from an offline density and transmission march in a 3D noise volume.
 vec2 cuv=vec2(.207+p.x*.576-drift*.00352,.127+p.y*1.806-.108*sin(.026*longitudinal));
 cuv+=.016*vec2(whisp-.5,mist(p*vec2(1.,.64)-.0012*advection)-.5);
 vec3 cloud=ferryClouds(cuv).rgb;
 vec3 stratus=ferryClouds(vec2(.794-.367*p.x+drift*.00617,.12+p.y*1.38+whisp*.083-.138*sin(.043*longitudinal))).rgb;
 float lit=mix(cloud.g,cloud.b,S(4.,41.,elevation));
 float front=S(.31,1.,cover);
 float depth=cloud.r*S(.023,.49,cover)*(.426+.549*S(.05,.533,cover)) + .35*cloud.r*cover;
 float veil=front*stratus.x;
 float opacity=sat(mix(depth,1.,veil)+.56*front*front);
 lit=mix(lit,stratus.b,veil*.79);
 vec3 cc=mix(vec3(.067,.16,.282),vec3(.612,.737,.859),day)*(.56+.67*lit);
 cc=mix(cc,mix(vec3(.319,.21,.339),vec3(1.17,.624,.313),S(.063,.84,lit)),amber);
 cc+=vec3(1.,.467,.44)*(.32+.32*lit)*twilight;
 cc=mix(cc,windTint*(.525+.556*lit+.163*haze),over*.865);
 // A turbulent lower shelf crosses the higher layer. Eroded edges catch in-cloud light.
 float billow=mist(vec2(p.x*.623-.007*drift,p.y*1.42-.0043*longitudinal+.00094*sec));
 float shelf=S(.135,.48,.29-p.y+.344*(billow-.5)+.114*(stratus.r-.4));
 cc*=1.+over*(.167*(billow-.5)-.065*shelf);
 cc*=1.+storm*(.39*(stratus.g-.39)+.34*(cloud.g-.33)+.19*(billow-.47)-.46*shelf);
 cc+=storm*vec3(.067,.081,.104)*gauss((p.y-.248-(billow-.5)*.21)/.086);
 vec2 conduit=(p-vec2(strike,cellY))*vec2(1.-.39*sheet,1.+.73*sheet);
 float density=sat(.27+.38*lit+.36*billow-.23*shelf);
 cc+=stormLight*vec3(.598,.704,1.)*local(conduit,.233)*density*(.67+.78*sheet);
 cc+=vec3(.921,.932,.924)*(.14+.17*lit)*day*(1.-over)*(1.-amber);
 cc+=evening*gauss(r/.216)*lit*.476*amber;
 cc+=vec3(.463,.737,1.)*gauss(mr/.174)*lit*.22*moonPower;
 sky=mix(sky,cc,opacity*(1.-.25*haze));
 sky=mix(sky,windTint*1.1,brume*(.88-.326*h));
 if(stormLight>.0001){
    // Arc atlas cells carry physically small bifurcations. The mountains occlude their lower ends.
    float width=.291*(.71+.21*spanTime);
    vec2 uv=vec2(.5+forkSign*(p.x-strike)/width,(p.y-.014)/(.384-.143*abs(strike-.46)));
    vec2 lateral=vec2(.5+(p.y-cellY-(p.x-strike)*.13*forkSign)/.159,.5+forkSign*(p.x-strike)/.473);
    uv=mix(uv,lateral,sheet);
    float bolt=texture(u_arcs,(clamp(uv,.008,.992)+vec2(mod(variant,2.),floor(variant*.5)))*.5).r;
    float vertical=S(.022,.107,p.y)*S(.461,.355,p.y);
    float buried=S(.18,.72,billow+.17*stratus.g)*S(.5,.31,abs(uv.y-.5));
    float port=mix(vertical,buried*.86,sheet)*S(.49,.411,abs(uv.x-.5))*S(.49,.432,abs(uv.y-.5));
    float back=mix(local(p-vec2(strike,.256),.164)*.157,local(conduit,.132)*.29,sheet);
    bolt=pow(max(0.,bolt),1.12);
    sky+=vec3(.729,.839,1.)*stormLight*(back+(1.63-.54*sheet)*bolt*port);
 }
 spec=S(-3.,.86,elevation)*fadeSun*(1.-.91*opacity);
 moonSpec=moonPower*(1.-.91*opacity)*fadeSun;
 // A soft aureole outside the disk and a narrow warm core.
 sky+=spec*vec3(1.,.876,.647)*(1.94*(1.-S(.024,.0267,r))+.575*exp(-r*32.));
 return sky;
}
// Surface coordinates in metres, intersected with the horizontal water plane.
// Four capillary bands advect across the viewing ray. Impact rings perturb the same normal.
// Wave fronts in lake metres. Shared phase sampled at the skiff and in the reflected ray.
// Dispersive rates are sqrt(g |k|). Small-scale normals remain independent of rigid hull motion.
vec3 gravityPhase(vec2 m){
 vec2 u=m-vec2(2.374,11.95);
 return vec3(dot(u,vec2(1.22,.49)),dot(u,vec2(-.84,1.91)),dot(u,vec2(3.41,1.53)))
    -sec*vec3(3.591,4.525,6.056)
    -vec3(drift*.213+longitudinal*.163,-drift*.148+longitudinal*.288,drift*.47+longitudinal*.164);
}
void impacts(vec2 g,float scale,float key, float mask,out vec2 gradient,out float sheen){
 vec2 cell=floor(g);
 vec2 h=seeds(cell+key);
 float epoch=sec*(.726+.47*h.x)+h.y*31.;
 float age=fract(epoch);
 vec2 seed=seeds(cell+vec2(47.,107.)*mod(floor(epoch),509.)+key);
 vec2 delta=fract(g)-.254-seed*.492;
 float radius=length(delta);
 float selected=S(seed.x*.86,seed.x*.86+.135,rain);
 float gate=selected*S(0.,.063,age)*S(1.,.31,age)*mask;
 float ring=radius-(.04+.211*age)*(.73+.24*h.y);
 float edge=gauss(ring/.024)-.68*gauss((ring-.041)/.026);
 float impact=gauss(delta.x/.025)*gauss((delta.y+.14*sin(19.*age))/.055)*S(.154,.037,age);
 gradient=scale*gate*delta/(radius+.018)*edge;
 sheen=scale*gate*(.22*max(edge,0.)+.69*impact);
}
vec2 wave(vec2 q, out float rings){
 float h=max(.0001,q.y-.5);
 float dist=2.5344/max(.017,h);
 vec2 m=vec2((q.x-.5)*1.1111,1.)*dist;
 vec2 c=m*vec2(1.46,2.17)-advection*vec2(.39,.47);
 c.x+=mist(m*.067-advection*.007)*1.77;
 vec2 w=rg(c*.97)+.618*rg(c*2.8+vec2(.22*sec,-.25*sec));
 #ifndef COMPACT
 w+=.347*rg(c*5.98+vec2(sec*.65,.52*sec))*S(.063,.31,h);
 w+=.233*rg(c*11.2+vec2(-drift*1.44,-sec*.41))*S(.14,.415,h);
 #endif
 float shear=mist(m*.052-advection*.0045);
 vec3 phase=gravityPhase(m);
 vec3 crests=cos(phase);
 vec2 slope=vec2(dot(crests,vec3(.22,-.092,.108)),dot(crests,vec3(.094,.19,.063)));
 w+=slope*(.563+.56*shear)*S(.014,.128,h);
 float drive=(.0166+.037*swell+.009*rain)*(1.-.42*frost)*(.56+.88*mist(m*.022-.009*advection));
 w+=.32*rg(m*vec2(4.4,11.9)-advection*vec2(.931,1.28))
       +.191*rg(m*vec2(10.3,31.1)-advection*vec2(.74,1.77));
 // Wind shadow and short diffracted ripples in the sheltered area below the hull.
 vec2 lee=vec2((m.x-2.37)*.43,m.y-11.95);
 float calm=exp(-dot(lee,lee)*.55);
 w*=1.-.45*calm;
 w.y+=.17*swell*calm*cos(14.*lee.y-phase.x);
 rings=0.;
 if(rain>.003){
   vec2 bump;float gleam;
   impacts(m*1.49,1.,93.,S(.067,.203,h),bump,gleam);
   w+=bump;rings+=gleam;
   #ifndef COMPACT
   // Independent orientation and spacing prevent a grid or repeated impacts in one spot.
   if(rain>.32){
     mat2 rot=mat2(.8,.6,-.6,.8);
     impacts(rot*m*2.31,.676,176.,S(.133,.283,h)*S(.32,.93,rain),bump,gleam);
     w+=bump*rot;rings+=gleam;
   }
   #endif
 }
 if(fishAge>0.&&fishAge<5.6){
   vec2 away=m-vec2(-3.3+migration*1.62,9.23+.93*migration);
   float z=length(away),k=z-fishAge*.548;
   float spread=S(0.,.44,fishAge)*S(5.6,1.18,fishAge)*(1.-rain)*(1.-snow)*(1.-cold)*motion;
   float crest=spread*(gauss(k/.027)+.65*gauss((k+.15)/.037)+.34*gauss((k+.327)/.045));
   w+=away/(z+.05)*crest*1.71;rings+=crest*.213;
 }
 if(song>.001){
   vec2 fromOar=m-vec2(.97,10.54);
   float rad=length(fromOar);
   float f=(rad-phrase*1.026);
   float waveEnergy=S(0.,.24,phrase)*S(4.7,1.68,phrase)*song;
   float crest=waveEnergy*(gauss(f/.055)+.59*gauss((f+.202)/.047));
   w+=fromOar/(rad+.04)*crest;
   rings+=crest*.147;
 }
 return w*vec2(.529,1.21)*drive*S(.005,.126,h);
}
vec3 tint(vec3 c){
 vec3 base=c*litTint;
 base+=vec3(.029,.052,.091)*(1.-day);
 base+=frost*vec3(.026,.044,.067)*(.6+.53*gray(c));
 return base;
}
vec3 landing(vec2 p,vec3 c){
 vec2 v=(p-vec2(.11866,.48696));
 float nearest=abs(v.x-clamp(floor(v.x/.01896+.5),0.,3.)*.01896);
 float frame=(1.-S(.00421,.00537,nearest))*(1.-S(.00678,.00855,abs(v.y)));
 float panes=.38+.62*S(.00025,.001,nearest)*S(.00028,.00137,abs(v.y+.00161));
 float k=(.271*gauss(nearest/.00692)*gauss(v.y/.0094)+.739*panes*frame);
 k*=.583+.417*S(.002,.014,abs(v.x-.038));
 float halo=local(p-vec2(.145,.487),.056);
 c+=lantern*(gold*(k*.974+halo*.14)+vec3(.167,.163,.037)*k);
 return c;
}
vec3 land(vec2 q,vec2 p,bool lake,vec2 slope,out float spec,out float moonSpec){
 vec3 c=firmament(p,spec,moonSpec);
 vec2 m=vec2(p.x+pan*.001,p.y/.52);
 if(hot>.001)m.x+=(mist(vec2(p.x*6.54,p.y*3.3+sec*.066))-.5)*.0075*hot*day*motion*gauss((p.y-.423)/.093);
 vec4 mt=texture(u_karst,m);
 float h=sat(2.*p.y);
 float low=gauss((p.y-.473)/.073);
 float v=gray(rgb(mt));
 float far=S(.234,.65,v);
 vec3 hill=mix(vec3(.018,.124,.15),vec3(.358,.508,.607),S(.103,.732,v));
 hill+=vec3(.485,.693,.73)*(v-.344)*.531;
 vec3 dusk=mix(vec3(.024,.041,.103),vec3(.438,.291,.307),S(.087,.642,v));
 dusk+=vec3(.573,.32,.198)*far*gauss((p.x-source.x)/.225)*.815;
 hill=mix(hill,dusk,amber);
 hill*=mix(vec3(.087,.243,.426),vec3(1.),day);
 hill+=vec3(.037,.064,.121)*(1.-day);
 hill+=twilight*vec3(.452,.263,.421)*far*.47;
 hill=mix(hill,windTint*(.421+.47*far),over*.8);
 float cloudlight=mist(p*vec2(.44,.645)-advection*.004);
 float bankFog=mist(vec2(p.x*.442,(p.y+.005)*2.047)-advection*vec2(.005,.0031));
 float ribbon=mist(p*vec2(.547,4.866)-advection*vec2(.008,.004));
 float veil=sat((.045+.69*brume)*(.74+.61*bankFog)+
    low*(.113+.18*over+.095*snow)+S(.47,.82,ribbon)*gauss((p.y-.445-.096*(bankFog-.5))/.054)*(.233+.46*brume));
 vec3 vapour=mix(horizon,windTint*1.13,sat(over+brume));
 // Scale-dependent microcontrast across the cut faces. Distant rock recedes into aerial perspective.
 float rock=mist(p*vec2(3.2,1.68)+.018*cloudlight);
 float folds=mist(vec2(p.x*11.87+p.y*2.5,p.y*5.18));
 hill*=.643+.625*cloudlight+.29*(rock-.5)+.143*(folds-.5);
 hill*=1.-.17*wet*(1.-far);
 float rockLight=sunlight(vec2(m.x,p.y),false);
 hill+=incident*beamStrength*(rockLight-.38)*.21;
 hill+=ice*frost*(.048+.062*far)*S(.21,.65,v);
 veil*=1.-.58*frost;
 if(fog>.006){
   // Different depths through the saddle. Wisps thread through the ridges, leaving clear pockets.
   float density=0.;
   for(int i=0;i<3;i++){
     float k=float(i);
     vec2 sampleAt=vec2(p.x*(.57+.28*k),p.y*(.94+k*.53));
     float billow=mist(sampleAt-advection*(.005+.0051*k)+vec2(.31*k,sec*.004));
     float y=.285+.076*k+.028*sin(6.*p.x+k+drift*.024)+.092*(cloudlight-.5)+.031*(bankFog-.5);
     density+=S(.21,.785,billow)*gauss((p.y-y)/(.082-.008*k));
   }
   veil=1.-(1.-veil*(1.-.45*fog))*exp(-density*fog*(1.12+.29*far));
 }
 float ribbons=gauss((p.y-.396+.098*(bankFog-.5))/.022)*S(.32,.77,ribbon);
 veil=sat(veil+.264*ribbons*(.25+brume+.49*over)+.31*hot*low);
 vapour=mix(vapour,vec3(1.,.813,.557),.53*hot*day);
 hill=mix(hill,vec3(.194,.29,.359)*(.41+.45*day)*(.76+v),storm*.49);
 hill=mix(hill,vapour,veil);
 hill=mix(hill,mix(skyHigh,horizon,.47),.21*far);
 hill+=vec3(.193,.278,.431)*gauss((p.y-.425)/.071)*(1.-day)*(.09+.51*bankFog);
 hill+=vec3(.46,.692,.93)*moonPower*local(p-moon,.213)*.116;
 hill+=amber*vec3(.597,.234,.066)*local(p-source,.206)*(.53+far*.76);
 hill+=vec3(.346,.187,.092)*fadeSun*gauss(length((p-source)*ratio)/.087);
 hill+=electric(p,.323)*vec3(.532,.693,1.)*(.056+.17*rockLight+.137*v+.12*folds);
 hill+=vec3(.038,.082,.122)*frost*(1.-day)*far;
 if(!lake){
  vec2 beam=p-source;
  float slant=beam.x/max(.041,beam.y+.115);
  float shafts=mist(vec2(.044*slant-.0016*drift,.362));
  hill+=vec3(.198,.132,.074)*S(.247,.696,shafts)*S(-.033,.18,beam.y)*amber*gauss(beam.x/.349);
 }
 c=mix(c,hill,mt.a);
 spec*=1.-mt.a;moonSpec*=1.-mt.a;
 // A second reflecting plane, offset for the forest's distance from the eye.
 float seam=mix(.5298,.54,S(.39,.676,q.x));
 bool rev=lake && q.y>seam;
 vec2 uv=vec2(q.x+pan*.0035,rev?max(0.,seam*2.-q.y):q.y);
 if(rev)uv+=slope*vec2(.723,.941)*S(.0,.172,q.y-seam);
 uv.x-=motion*(airX*.0037+windNow*.00176*sin(uv.x*47.3+sec*1.18-.54*drift))*S(.538,.29,uv.y);
 uv.y+=motion*.00176*windNow*sin(uv.x*55.+sec*.905-.17*drift)*S(.53,.22,uv.y);
 vec2 at=uv*vec2(1.,1./.58);
 vec4 forest=texture(u_banks,at);
 #ifndef COMPACT
 forest=mix(forest,texture(u_diffuse,at),sat(.27+.53*amber+over*.96+brume*.57+.148*cloudlight));
 #endif
 vec3 tr=rgb(forest);
 tr=tr*vec3(1.037,1.114,1.028);
 float crown=mist(uv*vec2(4.47,4.1));
 vec3 leaves=tint(tr)*(1.+.348*(crown-.5)-wet*.155);
 float sunlit=sunlight(uv,false);
 leaves+=incident*beamStrength*(.34*sunlit-.087*tr.g)*(.593+.71*cloudlight);
 leaves+=electric(uv,.438)*ice*(.031+.18*tr.g+.201*sunlit);
 leaves+=ice*frost*S(.16,.49,tr.g)*(.115+.196*crown)*(.73+.24*day);
 leaves+=.077*ice*wet*pow(max(0.,tr.g),1.7)*day;
 leaves+=vec3(.114,.173,.167)*cold*S(.38,.75,crown)*S(.152,.37,tr.g)*(.4+day);
 leaves+=vec3(.412,.133,.012)*max(.0,tr.g-.064)*amber*.943;
 leaves=mix(leaves,vapour,sat((.05+.422*brume+.062*over)*(.677+bankFog)+low*brume*.193));
 leaves=landing(uv,leaves);
 vec3 deep=mix(vec3(.03,.073,.107),vec3(.018,.236,.249),day);
 deep=mix(deep,vec3(.098,.095,.153),amber*.73);
 deep=mix(deep,windTint*.347,.6*over);
 deep+=frost*vec3(.034,.065,.088);
 if(lake){
  if(rev)c=mix(c,leaves,forest.a);
  float factor=sat((q.y-.5)*2.09);
  float fres=.12+.88*pow(max(0.,1.-factor*.278+slope.y*.65),5.);
  c=mix(deep,c*vec3(.859,.969,1.),sat(.28+.704*fres));
  c+=vec3(.165,.31,.29)*day*sq(factor)*(.48+.42*cloudlight)*(.55-.43*over);
  float crest=clamp(slope.y*1.146,-.05,.05);
  c*=1.+crest*(1.281+2.17*factor);
  c+=vapour*(.049*low+.012+crest*.83);
  c+=vec3(.13,.298,.297)*factor*fadeSun*day*(1.-amber)*.36;
  c+=vapour*(.007+.132*brume)*gauss((q.y-.513)/.028);
  if(!rev)c=mix(c,leaves,forest.a);
  c=mix(c,vapour,(.143+.344*brume)*gauss((q.y-.504)/.029)*(1.-forest.a));
 }else c=mix(c,leaves,forest.a);
 return c;
}
// Integrate the shallow fog above the water before drawing the skiff and foreground.
vec3 lakeMist(vec2 p,vec3 c,float layer){
 float optical=0.;
 float amount=fog+.247*rain+.13*snow;
 if(amount<.019)return c;
 for(int j=0;j<3;j++){
  float z=float(j);
  vec2 uv=p*vec2(.55+.34*z,1.75+.74*z)-advection*vec2(.014+.008*z,.004+.004*z);
  float f=mist(uv+vec2(.347*z,.0027*sec));
  float y=.524+.052*z+.025*(f-.5)+.062*layer+.014*sin(6.1*p.x+1.4*z-drift*.051);
  optical+=S(.255,.741,f)*gauss((p.y-y)/(.038+.018*z))/(1.+.62*z);
 }
 vec3 vapor=mix(horizon,windTint*1.21,.45+.42*over)+electric(p,.352)*ice*.27;
 vapor+=evening*gauss((p.x-source.x)/.207)*.39*amber;
 return mix(c,vapor,1.-exp(-optical*amount*mix(.91,.145,layer)));
}
vec3 lamp(vec3 c,vec2 p,float strength,bool reflect){
 vec2 xy=p-(reflect?glint:wick);
 float a=local(xy,.0082);
 float b=local(xy,.023);
 float d=local(xy,.073);
 c+=strength*(gold*(1.202*a+.338*b+.103*d)+vec3(.47,.483,.411)*a);
 return c;
}
float drops(vec2 p,float amt,float speed,float freq){
 float slant=.191*airX;
 vec2 g=(p+vec2(-(p.y-.5)*slant-.039*drift,-sec*speed))*vec2(1.83,.307)*freq;
 vec2 r=seeds(floor(g));
 float t=1.-abs(fract(g.x)*2.-1.);
 float y=1.-abs(fract(g.y)*2.-1.);
 return S(.72,1.,t)*y*y*S(1.-amt*.467,1.,r.x);
}
// Two small herons glide on offset wing cycles from the far side of the inlet.
float heron(vec2 p,float lead){
 float age=flightAge-lead*.95;
 vec2 pos=vec2(age*.051-.133+airX*.016,.323-.059*migration-.091*sin(.126*age)+.023*lead+.004*sin(.98*age));
 if(migration<.38)pos.x=1.-pos.x;
 vec2 a=(p-pos)*ratio/(.014-lead*.002);
 if(abs(a.x)>1.2||abs(a.y)>1.42)return 0.;
 float lift=sin(sec*9.57+lead*2.19)*S(-.48,.336,sin(sec*1.33+lead*1.26))*.771;
 float span=abs(a.x);
 float y=a.y+sin(span*2.386)*.235+span*lift+.143*pow(span,3.);
 float wing=(1.-S(.055,.147,abs(y)))*S(1.157,.676,span);
 float body=(1.-S(.067,.173,length(a*vec2(.49,1.))));
 return max(wing,body);
}
vec3 atmosphere(vec2 p,vec3 c){
 #ifndef COMPACT
 if(p.y<.394 && night<.5 && storm<.6&&flightAge>0.&&flightAge<25.){
   float f=max(heron(p,0.),heron(p,1.)*S(.27,.53,migration));
   c=mix(c,vec3(.027,.054,.064),f*.783*(1.-fog)*(1.-rain)*(1.-cold)*day*motion);
 }
 #endif
 if(rain>.001){
 float streaks=drops(p,rain,.571,122.)+.89*drops(p+vec2(.57,.039),rain,.838,74.);
 float nearRain=drops(p+vec2(.148,.515),rain,1.37,38.)*S(.295,.842,rain);
 c+=mix(ice,vec3(.8,.872,1.),storm)*(.233+.069*day+.124*electric(p,.55))*pow(rain,.54)*(streaks+.721*nearRain);
 c+=ice*drops(p-vec2(.222,.126),rain,.439,162.)*rain*.107;
 c+=gold*lantern*rain*local(p-wick,.12)*nearRain*.21;
 }
 if(snow>.001){
  for(int j=0;j<3;j++){
   float l=float(j);
   vec2 fl=p*ratio*(50.-18.*l)+vec2(-drift*(.89+.193*l),-sec*(2.27-.38*l)-longitudinal*.164);
   fl.x+=.48*sin(p.y*7.81+sec*.46+l);
   vec2 seed=seeds(floor(fl)+163.*l);
   vec2 ctr=.5+.296*vec2(sin(sec*.70+27.*seed.x),cos(sec*.45+25.*seed.y));
   float radius=length(fract(fl)-ctr);
   c+=vec3(.884,.949,1.)*gauss(radius/(.041+.016*l))*S(.54,.91,seed.y)*(.493+.043*l)*snow;
  }
 }
 if(night>.05 && rain<.75&&cold<.62){
  vec2 field=p*vec2(24.,8.);
  vec2 rnd=seeds(floor(field)+177.);
  vec2 center=.5+.31*vec2(sin(sec*.648+31.*rnd.x),cos(sec*.4+73.*rnd.y));
  float dist=length((fract(field)-center)*vec2(1.,1.875));
  c+=vec3(.911,.946,.381)*night*S(.641,.875,p.y)*S(.94,.999,rnd.y)*
     (.81*gauss(dist/.055)+.16*gauss(dist/.148))*sq(.5+.5*sin(sec*(.86+rnd.y)+rnd.x*42.))*(1.-cold)*(1.-rain)*(1.-wind);
 }
 return c;
}
void main(){
 vec2 st=FlutterFragCoord().xy/u_size;
 prepare();
 vec2 q=(st-.5)*(.963-.033*camera)+.5;
 float lift=.0024*motion*sin(sec*.285)+.003*pan;
 q.y+=lift;
 bool lake=q.y>.5;
 float rings=0.,spec=0.,moonSpec=0.;
 vec2 slopes=vec2(0.);
 if(lake)slopes=wave(q,rings);
 vec2 p=lake?vec2(q.x,1.-q.y)+slopes:q;
 vec3 c=land(q,p,lake,slopes,spec,moonSpec);
 // Hull responds to the two broader modes and cannot follow the capillary noise.
 if(q.y>.397&&q.y<.968)c=lakeMist(q,c,0.);
 vec3 boatPhase=gravityPhase(vec2(2.374,11.95))+.43;
 float amplitude=motion*(.00098+.00346*swell)*(1.-.51*frost);
 float bob=amplitude*dot(sin(boatPhase),vec3(.87,.46,.13));
 float roll=amplitude*dot(cos(boatPhase),vec3(3.41,-1.5,.29));
 vec2 v=q+vec2(.011*pan,0.);
 float adrift=S(.88,.808,v.x);
 v.x-=adrift*motion*(.0045*airX+.00125*sin(boatPhase.x*.37)*swell);
 float heave=adrift*(bob+roll*(v.x-.69));
 v.y-=heave;
 float flame=lantern*(1.+.023*sin(sec*5.4)+.018*sin(sec*3.19))+.137*pulse;
 if(lake){
  float skyshine=local(p-source,.094);
  float beam=gauss((p.x-source.x+slopes.x*.33)/.033);
  float sparkle=gauss((p.y-source.y)*13.)*skyshine;
  float glitz=gauss((p.y-source.y+slopes.y*1.112)*35.);
  float track=gauss((p.x-source.x+slopes.x*2.33)/.019);
  float strip=gauss((p.x-source.x+slopes.x*1.1)/.105);
  c+=vec3(1.,.735,.35)*spec*(.233*sparkle+.212*beam*gauss((p.y-source.y)/.206)
       +(.977*track+.184*strip)*glitz);
  c+=vec3(.611,.827,1.)*moonSpec*gauss((p.y-moon.y+slopes.y)*27.)*gauss((p.x-moon.x+slopes.x*2.13)/.029)*.341;
  c+=moonSpec*vec3(.366,.639,.896)*local(p-moon,.059)*.35;
  float shadeOffset=-solarWest*(.006+.028*amber)*fadeSun;
  float shadow=gauss((v.y-.733+.067*(v.x-.606))/.043)*S(.221,.105,abs(v.x-.68));
  shadow+=.271*beamStrength*gauss((v.y-.759-.012*solarSouth)/(.033+.027*amber))*S(.197,.106,abs(v.x-.684-shadeOffset));
  c*=1.-.625*shadow;
  vec2 reflect=v+slopes*vec2(.392,1.09)*S(.667,.899,v.y);
  // Pitch and heave reverse in the underwater camera. Pin near the waterline.
  reflect.y+=2.*heave*S(.689,.772,reflect.y);
  c+=stormLight*vec3(.492,.704,1.)*gauss((p.x-strike+slopes.x*1.53)/(.057+.077*sheet))*(.099+.189*gauss((p.y-cellY)/.26));
  vec2 mu=(vec2(reflect.x,1.-reflect.y)-vec2(.4375,0.))/vec2(.5,.35);
  vec4 sampleMirror=texture(u_mirror,mu);
  vec3 hull=tint(rgb(sampleMirror)*vec3(.92,.923,.846))*.816;
  hull*=1.-.24*wet;
  hull+=incident*beamStrength*.263*sunlight(vec2(reflect.x,1.-reflect.y),true);
  hull+=ice*electric(reflect,.601)*.143*gray(rgb(sampleMirror));
  hull+=texture(u_return,mu).rgb*flame*.628;
  c=mix(c,hull,sampleMirror.a*.895);
  c=lamp(c,reflect,flame*.896,true);
  c+=gold*gauss((reflect.x-.6634)/.014)*gauss((reflect.y-.83)/.103)*flame*.267;
  c+=gold*local((reflect-glint)*vec2(1.05,.55),.071)*flame*.099;
  c+=rings*mix(ice,vec3(1.,.694,.311),amber)*(.46+.61*day);
 }
 if(v.y>.5){
  vec2 at=(v-vec2(.4375,.5))/vec2(.5,.3);
  vec4 skiff=texture(u_boat,at);
  #ifndef COMPACT
  skiff=mix(skiff,texture(u_shade,at),sat(over+.56*brume));
  #endif
  vec3 bamboo=rgb(skiff)*vec3(1.178,1.113,1.074);
  vec3 hull=tint(bamboo)*(1.-wet*.29);
  float reedGrain=S(.27,.662,bamboo.r);
  float faceSun=sunlight(v,false);
  hull+=beamStrength*incident*(.349*faceSun-.081*gray(bamboo));
  hull+=electric(v,.58)*ice*(.012+.207*reedGrain+.19*faceSun);
  hull+=frost*ice*S(.658,.565,v.y)*(.053+.245*reedGrain)*(.777+.261*day);
  hull+=wet*vec3(.395,.667,.81)*reedGrain*gauss((v.y-.567)/.029)*(.201*day+.53*electric(v,.6));
  hull+=vec3(.173,.251,.348)*bamboo*(1.-day)*(.777+.43*moonPower);
  hull+=texture(u_lamp,at).rgb*flame*.924;
  hull+=ice*cold*.139*reedGrain*S(.65,.562,v.y)*(.33+.69*day);
  hull+=vec3(.176,.171,.148)*pow(max(.0,gray(bamboo)),2.)*day;
  hull+=gold*flame*local(v-wick,.134)*(.133+.22*bamboo.r);
  c=mix(c,hull,skiff.a);
  c=lamp(c,v,flame,false);
 }
 if(q.y>.397&&q.y<.968)c=lakeMist(q,c,1.);
 vec2 gr=q+vec2(pan*.018,pan*.004);
 float gust=motion*(.16+windNow)*(.74+.18*sin(sec*.634+.21*drift)+.12*sin(sec*1.473));
 float tip=S(.98,.725,q.y)*S(.54,.687,q.y);
 float arch=S(.25,.116,q.y);
 gr.x-=motion*(.029*tip+.013*arch)*airX;
 gr.x+=gust*tip*(.017*sin(sec*1.786+q.x*9.3)+.0043*sin(sec*3.56+q.x*31.-q.y*4.1))
       +arch*gust*.0054*sin(1.11*sec+q.x*22.);
 gr.y+=.009*airZ*motion*(arch+.68*tip)+.0064*gust*sin(.828*sec+q.x*7.)*arch+.006*gust*tip*sin(sec*1.68+q.x*18.);
 vec4 reed=texture(u_garden,gr);
 vec3 straw=rgb(reed)*vec3(1.216,1.231,1.05);
 vec3 bank=tint(straw)*(1.-.249*over-.18*wet);
 bank+=ice*cold*(.115+.266*frost)*S(.229,.66,straw.g)*(.63+day);
 bank+=electric(q,.722)*ice*(.054+.208*straw.g);
 bank+=vec3(.88,.367,.092)*pow(max(.0,straw.g),1.343)*amber*.501;
 c=mix(c,bank,reed.a);
 c=atmosphere(q,c);
 // Soft shoulder on high lights, deep petrol shadows.
 c=max(c,vec3(.0));
 c=mix(c,gray(c)*vec3(.92,.981,1.05),.253*cold);
 c*=1.-.34*pow(length((st-.5)*vec2(1.03,1.)),2.);
 c=vec3(.008,.014,.023)+max(vec3(0.),c-.021)*1.074;
 c=min(c,.81)+.19*(1.-exp(-max(c-.81,0.)*5.263));
 c+=.0045*(ferryWind(st*vec2(2.5,1.5625)).r-.5);
 colour=vec4(c,1.);
}
