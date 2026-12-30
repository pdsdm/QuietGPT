const Brand = (() => {
  const RAMP = ' .:-=+*o#%@'
  const MARK = ['.XXX.', 'X...X', 'XXXXX', 'XX.XX', 'XXXXX']
  const DRAWINGS = {
    chat: ['.XXXXXXX.', 'XXXXXXXXX', 'XX.X.X.XX', 'XXXXXXXXX', '.XXXXXXX.', '..XX.....', '..X......'],
    key: ['.XXX.......', 'X...X......', 'X...XXXXXXX', 'X...X..X.X.', '.XXX...X.X.'],
    phone: ['XXXXXX', 'X....X', 'X....X', 'X....X', 'X....X', 'X....X', 'X....X', 'XXXXXX', 'XX..XX', 'XXXXXX'],
    keyboard: ['XXXXXXXXXXX', 'X.X.X.X.X.X', 'XXXXXXXXXXX', 'X.X.X.X.X.X', 'XXXXXXXXXXX', 'XX.......XX', 'XXXXXXXXXXX'],
    calendar: ['.X.....X.', 'XXXXXXXXX', 'XXXXXXXXX', 'X.......X', 'X.X.X.X.X', 'X.......X', 'X.X.X...X', 'X.......X', 'XXXXXXXXX'],
    file: ['XXXXX..', 'X...XX.', 'X...XXX', 'X.....X', 'X.XXX.X', 'X.....X', 'X.XXX.X', 'X.....X', 'XXXXXXX'],
    chip: ['..X.X.X..', '.XXXXXXX.', 'XX.....XX', '.X.XXX.X.', 'XX.XXX.XX', '.X.XXX.X.', 'XX.....XX', '.XXXXXXX.', '..X.X.X..'],
    plane: ['.....X.....', '....XXX....', '....XXX....', '....XXX....', '..XXXXXXX..', 'XXXXXXXXXXX', 'XX..XXX..XX', '....XXX....', '....XXX....', '...XXXXX...', '...X.X.X...'],
    pen: ['......XX.', '.....X.XX', '....XXX.X', '...XXXXX.', '..XXXXX..', '.XXXXX...', '.XXXX....', 'X.XX.....', 'XX.......'],
  }
  const MSG=['Are we still on for dinner tonight?','I got the results back from the doctor.','Can you help me write to my landlord?','I have not told anyone about the new job.','Remind me to call Ana on Friday at nine.','What does this contract really say?','I need a kinder way to say no.','Send the report before noon, please.'];
  const QUAD = '#version 300 es\nin vec2 a;void main(){gl_Position=vec4(a,0.,1.);}'
  const SURFACE = `#version 300 es
precision highp float;precision highp sampler2D;
uniform vec2 res;uniform float dpr,t,light,cell,bg,lens,matA,matB;uniform int kind;uniform vec4 a,b,m;
#define fxu m_x()
float m_x();uniform vec3 ring;uniform vec2 ptr;uniform vec3 trail[28];uniform sampler2D shp,atlas;out vec4 o;
const float N=15.;
float hash(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
float box(vec2 p,vec2 b,float r){vec2 q=abs(p)-b+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}
float smax(float a,float b,float k){float h=clamp(.5+.5*(a-b)/k,0.,1.);return mix(b,a,h)+k*h*(1.-h);}
float seg(vec2 p,float x0,float x1){return length(vec2(p.x-clamp(p.x,min(x0,x1),max(x0,x1)),p.y));}
float unit(){return kind==0?min(res.x,res.y)*.265:kind==1?res.y*.5:res.y*.5;}
vec2 swirl(vec2 p,float k){return k*(.105*sin(p.yx*3.9+vec2(t,-t*.82))+.053*sin(vec2(p.x+p.y,p.x-p.y)*4.3+.73*t));}
float field(vec2 px){
float u=unit();vec2 p=(px-.5*res)/u;vec2 m=(ptr-.5*res)/u;vec2 dm=p-m;float near=exp(-dot(dm,dm)*(kind==1?5.:7.));
float rr=ring.z/u,rd=length(px-ring.xy)/u-rr,wave=ring.z>0.?exp(-14.*rd*rd)*exp(-rr*.55):0.;
if(kind==1){
vec2 uv=clamp(px/res,.004,.996);return texture(shp,vec2(uv.x,1.-uv.y)).r;}
if(kind==2){
float r=a.y;float W=res.x/res.y-a.z;float d=seg(p,-W,W);return(r*r-d*d)*.62;}
if(kind==3){
float W=res.x/res.y;float hl=a.z,h=mix(-W+1.+hl,W-1.-hl,a.x);float d=seg(p,mix(h-hl,-W+1.,b.y),h+hl),k=b.w>0.?b.w:.76;if(b.z>0.){float u=clamp((p.x-h)/(hl+k),-1.,1.);k-=b.z*.30*(1.-u*u);}return(k*k-d*d)*.8;}
if(kind==4){
float W=res.x/res.y;float y=p.y+.16*sin(2.2*p.x-t*2.6)*sin(.7*p.x+t);float e=(1.-smoothstep(W*.55,W*.94,abs(p.x)));
float r=.06+.30*e*pow(.5+.5*sin(1.15*p.x-t*2.2),2.)+.05*e;return e*r*r-y*y-(1.-e)*.01;}
if(kind==5){
float W=res.x/res.y-1.;float d=seg(p,-W,mix(-W,W,a.x));return .86*.86-d*d;}
return -1.;}
vec2 liquid(vec2 p,float W,inout vec3 n){vec2 w=vec2(0.);int e=int(m.x+.5);float K=m.y,A=m.z;
if(e==1){vec2 d=p-vec2(m.w,0.);float l=length(d),f=l-K*(W+abs(m.w)+2.);w=d/max(l,.05)*sin(f*6.)*exp(-f*f*.9)*1.5*(1.-K*.6);}
if(e==12){w=m.w*vec2(sin(p.x*3.1-K)*1.05+sin(p.y*2.6+p.x*1.3-K*.7)*.5,cos(p.x*2.3-K*1.2)*.75);}
if(e==11){float g=K*12.566;w=vec2(cos(p.x*2.2-g)*.8,sin(p.x*2.2-g)*.5)*smoothstep(0.,.06,K)*smoothstep(1.,.94,K);}
n=normalize(n+vec3(w*smoothstep(.05,.6,n.z),0.));
return vec2(1.,0.);}
float m_x(){return m.x;}
vec2 shade(vec2 px){
float u=unit(),s=field(px);if(s<-.25)return vec2(0.);
float e=kind==1?2.6:1.2;vec2 g=vec2(field(px+vec2(e,0.))-field(px-vec2(e,0.)),field(px+vec2(0.,e))-field(px-vec2(0.,e)))/(2.*e/u);
float d=-s/max(length(g),.02)*u;float al=clamp(.5-d,0.,1.)*smoothstep(-.06,-.02,s);if(al<=0.)return vec2(0.);
float z=sqrt(max(s,0.));vec3 n=normalize(vec3(-.5*g,z+.0008));vec2 p=(px-.5*res)/u;
if(kind==1||kind==2||kind==3||kind==5){vec2 q=p*(kind==1?1.05:1.25);if(kind==3)q.x-=a.x*3.;q+=.7*sin(q.yx*1.4+t*vec2(.9,.7));q+=.4*sin(q.yx*2.3-t*vec2(.7,1.1));n=normalize(n+vec3(sin(q.x*1.5+q.y),cos(q.y*1.7-q.x*.6),0.)*.34*smoothstep(.2,.9,n.z)*(kind==1?.62:kind==2?.03:kind==3?.10:.12));}
vec2 lq=vec2(1.,0.);if(m.x>.5){float W=res.x/res.y;vec2 lp=p;if(kind==3){lp.x-=mix(-W+1.+a.z,W-1.-a.z,a.x);if(b.y<.01)W=a.z+.76;}lq=liquid(lp,W,n);}
vec3 r=reflect(vec3(0.,0.,-1.),n);r.y=-r.y;
float h=r.y+.26*r.x+(kind==1?.07:kind==2?.012:kind==3?.03:.05)*sin(4.*r.x+r.z+t*.8)+(kind==2?.05*sin(p.x*.55-t*.5):0.);
float v=.045+.52*(1.-smoothstep(-.68,.02,h));v+=.45*exp(-16.*(h+.33)*(h+.33))+.9*exp(-90.*(h-.48)*(h-.48))+.37*exp(-22.*(h-.74)*(h-.74));
v*=.29+.71*smoothstep(-.96,.14,r.z);v+=.73*pow(clamp(-.85*r.x-.46*r.z,0.,1.),7.)+.85*pow(clamp(.91*r.x-.39*r.z,0.,1.),13.);
if(kind==3)v=mix(v,.42+.58*v,a.w);
if(kind==2){v*=mix(1.,.38,exp(-.55*p.x*p.x));if(a.x>0.&&a.x<1.){float W=res.x/res.y+1.2;v+=1.1*exp(-pow((p.x+p.y*.4-mix(-W,W,a.x))*1.5,2.));}}
v=v*lq.x+lq.y;v=mix(v,mix(.99,.16,light),pow(clamp(1.-n.z,0.,1.),3.5));return vec2(clamp(v,0.,1.),al);}
float sea(vec2 q){q+=.55*sin(q.yx*.95+t*vec2(.27,.21));q+=.22*sin(q.yx*1.7-t*vec2(.17,.23)+1.7);return sin(q.x*1.15+q.y*.8)+.5*sin(q.y*1.45-q.x*.6+t*.19);}
void main(){
if(kind==6){vec2 q=(gl_FragCoord.xy/dpr-.5*res)/res.x*(a.z>0.?a.z:2.05);float e=.012,s0=sea(q);vec3 n=normalize(vec3(s0-sea(q+vec2(e,0.)),s0-sea(q+vec2(0.,e)),e*3.1));vec3 r=reflect(vec3(0.,0.,-1.),n);float h=r.y+.35*r.x,y=1.-gl_FragCoord.y/dpr/res.y;
float f=.10+.78*exp(-15.*(h-.40)*(h-.40))*(.55+.45*smoothstep(-.9,.6,r.x))+.42*smoothstep(-.05,-.80,h)+.35*exp(-70.*(h+.30)*(h+.30));float room=mix(1.,.34,smoothstep(a.y-.10,a.y+.06,y));float k=clamp(f,0.,1.)*a.x*room*smoothstep(0.,.10,y)*smoothstep(1.,.88,y);k+=(hash(gl_FragCoord.xy)-.5)/255.;k=max(k,0.);o=vec4(vec3(light>.5?.04:1.)*k,k);return;}
vec2 px=gl_FragCoord.xy/dpr;vec2 cs=vec2(cell*.62,cell),id=floor(px/cs),c=(id+.5)*cs;float h=hash(id);
float m=length(c-ring.xy)<ring.z+(h-.5)*cell*5.?matB:matA;
float L=lens*clamp((b.x-length(c-ptr))/(cell*5.)+h-.5,0.,1.);if(kind==1){L=1.25*clamp((b.x-length(c-ptr))/(cell*5.),0.,1.)*lens;for(int i=0;i<28;i++){if(trail[i].z<=0.)break;L=max(L,clamp((b.x*(.55+.45*trail[i].z)-length(c-trail[i].xy))/(cell*5.),0.,1.)*trail[i].z);}L=L+h>1.?1.:0.;}
if(L>.5)m=1.-m;
float fxm=fxu;float inkc=light>.5?.04:1.;
if(m<.5){vec2 v=shade(px);if(fxm>.5){float q=.25/dpr;v=.25*(shade(px+vec2(q,q*.4))+shade(px+vec2(-q*.4,q))+shade(px+vec2(-q,-q*.4))+shade(px+vec2(q*.4,-q)));}o=vec4(vec3(v.x)*v.y,v.y);if(v.y>.02||bg<=0.)return;}
vec2 v=shade(c);float gi,al;
if(v.y>.35&&m>.5){float w=light>.5?1.-v.x*.86:v.x;w=clamp(pow(w,1.35)*1.5,0.,1.);
vec2 g=vec2(field(c+vec2(2.,0.))-field(c-vec2(2.,0.)),field(c+vec2(0.,2.))-field(c-vec2(0.,2.)));float s=field(c),d=s/max(length(g)/4.,1e-5);
if(d<cell*.55){float an=mod(atan(g.y,g.x)+6.2832,3.14159)/3.14159*4.;float q=mod(floor(an+.5),4.);gi=11.+q;al=.95;}
else{gi=1.+floor(w*9.99);al=.28+.72*w;}}
else{if(bg<=0.){o=vec4(0.);return;}
float s=field(c);vec2 p=(c-.5*res)/res.y;float w=sin(p.x*5.+t*.5+sin(p.y*6.-t*.3)*1.4)*cos(p.y*7.-t*.4+p.x*2.);
float rd=length(c-ring.xy)-ring.z;w=.34*smoothstep(.15,1.,w)+(ring.z>0.?.7*exp(-rd*rd/900.)*exp(-ring.z/res.y*.9):0.)+.55*lens*exp(-pow(length(c-ptr)/(b.x*1.25),4.));
if(kind==1&&s>-.06)w*=.15;gi=floor(clamp(w,0.,1.)*7.99);al=.2+.5*w;if(gi<1.){o=vec4(0.);return;}al*=bg;}
vec2 f=(px-id*cs)/cs;float k=textureLod(atlas,vec2((gi+f.x)/N,1.-f.y),max(0.,log2(64./(cell*dpr))-.4)).r*al;o=vec4(vec3(inkc)*k,k);}`
  const SOLID = `#version 300 es
precision highp float;precision highp sampler2D;
uniform vec2 res,rot,opn,ptr;uniform float dpr,t,light,cell,form,flash,lens;uniform int shape,mat;uniform sampler2D atlas,txt,pic;uniform vec2 off;uniform float zoom;out vec4 o;
const float N=15.;
float hash(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
float box(vec2 p,vec2 b,float r){vec2 q=abs(p)-b+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}
float smax(float a,float b,float k){float h=clamp(.5+.5*(a-b)/k,0.,1.);return mix(b,a,h)+k*h*(1.-h);}
float ext(float d,float z,float h,float r){vec2 w=vec2(d+r,abs(z)-h+r);return min(max(w.x,w.y),0.)+length(max(w,0.))-r;}
vec3 inv(vec3 p){float a=cos(rot.y),b=sin(rot.y);p=vec3(p.x,a*p.y+b*p.z,-b*p.y+a*p.z);a=cos(rot.x);b=sin(rot.x);return vec3(a*p.x-b*p.z,p.y,b*p.x+a*p.z);}
vec3 fwd(vec3 p){float a=cos(rot.x),b=sin(rot.x);p=vec3(a*p.x+b*p.z,p.y,-b*p.x+a*p.z);a=cos(rot.y);b=sin(rot.y);return vec3(p.x,a*p.y-b*p.z,b*p.y+a*p.z);}
vec3 sh(vec3 p){p.y-=.34+opn.x;p.x+=.47;float a=cos(opn.y),b=sin(opn.y);p.xz=vec2(a*p.x-b*p.z,b*p.x+a*p.z);p.x-=.47;return p;}
vec2 map(vec3 p){
if(shape==2){vec2 g=p.xy-vec2(0.,.12);vec2 w=g/3.2+.5;float d=texture(pic,vec2(w.x,1.-w.y)).r+length(max(abs(g)-1.58,0.));return vec2(ext(d,p.z,.27,.045),1.);}
if(shape==0&&mat==0){
vec3 w=p+.022*sin(p.yzx*2.7+vec3(.4,1.9,3.1))+.008*sin(p.zxy*5.9+vec3(2.2,.3,1.1));
float b=ext(box(w.xy-vec2(.01,-.43),vec2(.83,.61),.28),w.z,.36,.17);
float k=-smax(.135-length(w.xy-vec2(0.,-.33)),-box(w.xy-vec2(.006,-.53),vec2(.068,.20),.06),.05);
b=smax(b,-smax(k,.08-p.z,.03),.05);
vec3 q=sh(p);q+=.015*sin(q.yzx*3.3+vec3(1.3,.2,2.4));
float s=q.y>0.?length(vec2(length(q.xy)-.47,q.z)):length(vec3(abs(q.x)-.47,min(q.y+(q.x<0.?1.:.42),0.),q.z));s-=.148+.008*sin(q.x*4.1+q.y*3.3+.7);
return vec2(-smax(-b,-s,.028),b<s?0.:1.);}
if(shape==0){
float b=ext(box(p.xy-vec2(0.,-.42),vec2(.80,.60),.24),p.z,.30,.12);
float k=min(length(p.xy-vec2(0.,-.33))-.125,box(p.xy-vec2(0.,-.53),vec2(.058,.17),.03));
b=smax(b,-max(k,.06-p.z),.035);
vec3 q=sh(p);float s=q.y>0.?length(vec2(length(q.xy)-.47,q.z)):length(vec3(abs(q.x)-.47,min(q.y+(q.x<0.?1.:.42),0.),q.z));s-=.135;
return b<s?vec2(b,0.):vec2(s,1.);}
vec2 g=p.xy/.37;float l=opn.x/.37;
float b=max(box(g-vec2(0.,-1.),vec2(2.5,1.5),.05),-box(g-vec2(0.,-1.),vec2(.5),.05));
float s=min(box(g-vec2(0.,2.+l),vec2(1.54,.5),.05),min(box(g-vec2(2.,.7+l),vec2(.5,.8),.05),box(g-vec2(-2.,.5+l*.5),vec2(.5,1.+l*.5),.05)));
return vec2(ext(min(b,s)*.37,p.z,.34,.045),0.);}
float env(vec3 n){vec3 r=reflect(vec3(0.,0.,-1.),n);r.y=-r.y;float h=r.y+.26*r.x+.12*sin(4.*r.x+r.z+t*.8);
float v=.045+.52*(1.-smoothstep(-.68,.02,h));v+=.45*exp(-16.*(h+.33)*(h+.33))+.9*exp(-90.*(h-.48)*(h-.48))+.37*exp(-22.*(h-.74)*(h-.74));
v*=.29+.71*smoothstep(-.96,.14,r.z);v+=.73*pow(clamp(-.85*r.x-.46*r.z,0.,1.),7.)+.85*pow(clamp(.91*r.x-.39*r.z,0.,1.),13.);
return v;}
vec3 flow(vec3 p){vec3 q=p*1.9;q+=.75*sin(q.yzx*1.3+t*vec3(.62,.5,.71));q+=.42*sin(q.zxy*2.1-t*vec3(.8,.66,.57));return vec3(sin(q.x*1.5+q.y),cos(q.y*1.7-q.x*.6),0.);}
float U(){return min(res.x,res.y)/2.9*zoom;}
bool hitp(vec2 px,out vec3 p,out vec3 n,out float id,out float al){
float u=U();vec2 q=(px-.5*res-off)/u+vec2(0.,.12);al=0.;id=0.;p=n=vec3(0.);if(dot(q,q)>4.4)return false;
vec3 a=inv(vec3(q,2.6)),d=inv(vec3(0.,0.,-1.));float k=0.,best=9.,bk=0.,e=1.1/u;vec2 m;
for(int i=0;i<96;i++){m=map(a+d*k);if(m.x<best){best=m.x;bk=k;id=m.y;}if(m.x<.0012||k>5.2)break;k+=m.x*(mat==0&&shape==0?.74:.92);}
if(best>e)return false;al=best<.004?1.:1.-best/e;p=a+d*bk;vec2 h=vec2(1.,-1.)*.0035;
n=normalize(h.xyy*map(p+h.xyy).x+h.yyx*map(p+h.yyx).x+h.yxy*map(p+h.yxy).x+h.xxx*map(p+h.xxx).x);return true;}
float ao(vec3 p,vec3 n){return clamp(.35+.65*map(p+n*.16).x/.16,0.,1.);}
float chrome(vec3 p,vec3 n){vec3 w=fwd(n);vec3 f=flow(p);float face=smoothstep(.2,1.,w.z);vec3 m=normalize(w+f*mix(.10,.33,face)*(res.y<60.?.22:shape==0&&mat==0?.68:1.));
float v=env(m)*mix(.35,1.,ao(p,n));v+=flash*exp(-pow((p.y+p.x*.4+1.6-flash*3.4)*3.,2.));return clamp(mix(v,mix(.99,.16,light),pow(clamp(1.-w.z,0.,1.),3.5)),0.,1.);}
float lit(vec3 p,vec3 n,float sp){vec3 w=fwd(n);vec3 L=normalize(vec3(-.62+.25*sin(t*.6),.72,.62));float f=max(dot(w,L),0.);float s=pow(max(dot(normalize(L+vec3(0.,0.,1.)),w),0.),sp);
return (.05+.62*f+.55*s+.35*pow(1.-max(w.z,0.),2.)*smoothstep(-.3,.6,w.x))*mix(.3,1.,ao(p,n));}
float word(vec2 c){c/=2.72;float row=floor(c.y*32.);c.x+=(mod(row,2.)<1.?1.:-1.)*t*.006*(1.+hash(vec2(row,3.)));return texture(txt,vec2(c.x,-c.y)).r;}
float keyh(vec3 p,float id){return id<.5&&p.z>0.?1.-smoothstep(0.,.02,min(length(p.xy-vec2(0.,-.33))-.135,box(p.xy-vec2(0.,-.53),vec2(.068,.18),.03))):0.;}
void main(){
vec2 px=gl_FragCoord.xy/dpr;vec3 p,n;float id,al;float ink=light>.5?.04:1.;
if(mat==2){
vec2 q=(px-.5*res-off)/U()+vec2(0.,.12);vec2 ed=min(px,res-px);float fade=smoothstep(0.,50.,min(ed.x,ed.y));
bool hit=hitp(px,p,n,id,al);float bgk=.34*fade*(1.-form)*word(q);
if(!hit){o=vec4(vec3(ink)*bgk,bgk);return;}
vec2 c;vec3 a=abs(n);if(id>.5){vec3 s=sh(p);float along=s.y>0.?atan(s.x,s.y)*.47+(1.):(s.x<0.?s.y+.26:1.74-s.y);float rr=s.y>0.?length(s.xy)-.47:abs(s.x)-.47;c=vec2(along,atan(rr,s.z)*.135);}
else c=a.z>max(a.x,a.y)?p.xy:a.x>a.y?vec2(p.z*-sign(n.x)+.8,p.y):vec2(p.x,-p.z);
float hole=keyh(p,id);
float w=word(c)*(1.-hole),v=lit(p,n,22.)*(1.-.85*hole)+flash*exp(-pow((p.y+1.6-flash*3.4)*3.,2.));float x;
if(light>.5){float b=mix(.70,.97,clamp(v*1.25,0.,1.));x=mix(b,b*.06,w*(.95-.45*clamp(v-.25,0.,1.)));}
else x=.03+.16*v+w*clamp(.34+1.15*v,0.,1.);
float k=al*form;float A=k+bgk*(1.-k);o=vec4(vec3(clamp(x,0.,1.))*k+vec3(ink)*bgk*(1.-k),A);return;}
if(mat==1){
vec2 cs=vec2(cell*.62,cell),i=floor(px/cs),c=(i+.5)*cs;float h=hash(i);
float mel=lens*smoothstep(78.,34.,length(px-ptr));vec4 under=vec4(0.);if(mel>0.&&hitp(px,p,n,id,al)){float v=chrome(p,n);under=vec4(vec3(v),1.)*al*mel;}
if(!hitp(c,p,n,id,al)){o=under;return;}
float hole=keyh(p,id);if(hole>.5){o=under;return;}
float v=.04+lit(p,n,14.)*1.2+.75*smoothstep(.45,1.,chrome(p,n));v+=flash*exp(-pow((p.y+1.6-flash*3.4)*3.,2.));v=clamp(v,0.,1.);vec3 w=fwd(n);
float d=light>.5?1.-v*.86:v;float gi=1.+floor(clamp(pow(d,.8)*1.08,0.,1.)*9.99),A=.34+.66*d;
if(w.z<.24){float an=mod(atan(w.y,w.x)+6.2832,3.14159)/3.14159*4.;gi=11.+mod(floor(an+.5),4.);A=.9;}
vec2 f=(px-i*cs)/cs;float k=textureLod(atlas,vec2((gi+f.x)/N,1.-f.y),max(0.,log2(64./(cell*dpr))-.4)).r*A;k=min(1.,k*1.25)*(1.-mel);o=vec4(vec3(ink)*k,k)+under;return;}
if(!hitp(px,p,n,id,al)){o=vec4(0.);return;}
float v=chrome(p,n);o=vec4(vec3(v)*al,al);}`
  const MONO = 'ui-monospace,"SF Mono",Menlo,Consolas,monospace'
  const FACE = '"QuietGPT Geist",Geist,system-ui,sans-serif'

  const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x))
  const mix = (a, b, k) => a + (b - a) * k
  const ease = (a, b, t) => { const x = clamp((t - a) / (b - a)); return x * x * (3 - 2 * x) }
  const spring = (t, response = 0.5, damping = 0.85) => {
    if (t <= 0) return 0
    const w = 2 * Math.PI / response
    const d = w * Math.sqrt(1 - damping * damping)
    return 1 - Math.exp(-damping * w * t) * (Math.cos(d * t) + damping * w / d * Math.sin(d * t))
  }

  const screen = document.createElement('canvas')
  const gl = screen.getContext('webgl2', { alpha: true, premultipliedAlpha: true, preserveDrawingBuffer: true })
  const U = {}, S = {}
  let surface, solid

  function build(source) {
    const program = gl.createProgram()
    for (const [kind, text] of [[gl.VERTEX_SHADER, QUAD], [gl.FRAGMENT_SHADER, source]]) {
      const shader = gl.createShader(kind)
      gl.shaderSource(shader, text)
      gl.compileShader(shader)
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) console.error(gl.getShaderInfoLog(shader))
      gl.attachShader(program, shader)
    }
    gl.bindAttribLocation(program, 0, 'a')
    gl.linkProgram(program)
    return program
  }

  function picture(unit, canvas, repeat) {
    gl.activeTexture(gl.TEXTURE0 + unit)
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture())
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, canvas)
    gl.generateMipmap(gl.TEXTURE_2D)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR)
    if (!repeat) {
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    }
    gl.activeTexture(gl.TEXTURE0)
  }

  function glyphSheet() {
    const all = RAMP + '|/-\\'
    const c = document.createElement('canvas')
    c.width = all.length * 40
    c.height = 64
    const g = c.getContext('2d')
    g.fillStyle = '#000'
    g.fillRect(0, 0, c.width, 64)
    g.fillStyle = '#fff'
    g.font = '600 58px ' + MONO
    g.textAlign = 'center'
    g.textBaseline = 'middle';
    [...all].forEach((s, i) => g.fillText(s, i * 40 + 20, 34))
    return c
  }

  function messageSheet() {
    const c = document.createElement('canvas')
    c.width = c.height = 2048
    const g = c.getContext('2d')
    const w = 2048 / 76
    g.fillStyle = '#000'
    g.fillRect(0, 0, 2048, 2048)
    g.fillStyle = '#fff'
    g.font = '700 47px ' + MONO
    g.textAlign = 'center'
    g.textBaseline = 'middle'
    for (let y = 0; y < 32; y++) {
      let line = '', i = y * 3, more = true
      while (more) {
        more = false
        for (let j = 0; j < 8; j++) {
          const m = MSG[(i + j) % 8]
          if (line.length + m.length < 76) { line += m + ' '; i += j + 1; more = true; break }
        }
      }
      const gap = 76 / line.length;
      [...line].forEach((s, x) => g.fillText(s, (x + 0.5) * gap * w, y * 64 + 33))
    }
    return c
  }

  if (gl) {
    gl.getExtension('OES_texture_float_linear')
    surface = build(SURFACE)
    solid = build(SOLID)
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer())
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW)
    gl.enableVertexAttribArray(0)
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0)
    for (const n of ['res', 'dpr', 't', 'light', 'cell', 'bg', 'lens', 'matA', 'matB', 'kind', 'a', 'b', 'm', 'ring', 'ptr', 'trail', 'shp', 'atlas']) U[n] = gl.getUniformLocation(surface, n)
    for (const n of ['res', 'rot', 'opn', 'ptr', 'dpr', 't', 'light', 'cell', 'form', 'flash', 'lens', 'shape', 'mat', 'atlas', 'txt', 'pic', 'off', 'zoom']) S[n] = gl.getUniformLocation(solid, n)
    picture(1, glyphSheet())
    picture(2, messageSheet(), true)
    gl.useProgram(surface)
    gl.uniform1i(U.shp, 0)
    gl.uniform1i(U.atlas, 1)
    gl.useProgram(solid)
    gl.uniform1i(S.pic, 0)
    gl.uniform1i(S.atlas, 1)
    gl.uniform1i(S.txt, 2)
  }

  function edt(f,w,h){const n=Math.max(w,h),d=new Float64Array(n),v=new Int32Array(n),z=new Float64Array(n+1),q=new Float64Array(n);
const run=(get,set,m)=>{for(let i=0;i<m;i++)q[i]=get(i);let k=0;v[0]=0;z[0]=-1e20;z[1]=1e20;for(let i=1;i<m;i++){let s;do{const r=v[k];s=(q[i]+i*i-q[r]-r*r)/(2*i-2*r)}while(s<=z[k]&&--k>-1);k++;v[k]=i;z[k]=s;z[k+1]=1e20}k=0;for(let i=0;i<m;i++){while(z[k+1]<i)k++;const r=v[k];d[i]=(i-r)*(i-r)+q[r]}for(let i=0;i<m;i++)set(i,d[i])};
for(let x=0;x<w;x++)run(i=>f[i*w+x],(i,y)=>f[i*w+x]=y,h);for(let y=0;y<h;y++)run(i=>f[y*w+i],(i,x)=>f[y*w+i]=x,w);return f}

  function distances(pixels, w, h) {
    const inside = new Float64Array(w * h), outside = new Float64Array(w * h)
    for (let i = 0; i < w * h; i++) {
      const a = pixels[i * 4 + 3] / 255
      inside[i] = a >= 1 ? 1e9 : Math.max(0, a - 0.5) ** 2
      outside[i] = a <= 0 ? 1e9 : Math.max(0, 0.5 - a) ** 2
    }
    edt(inside, w, h)
    edt(outside, w, h)
    return [inside, outside]
  }

  function upload(values, w, h) {
    const texture = gl.createTexture()
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D, texture)
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.R16F, w, h, 0, gl.RED, gl.FLOAT, values)
    for (const p of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D, p, gl.LINEAR)
    for (const p of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, p, gl.CLAMP_TO_EDGE)
    return texture
  }

  function drawing(pattern) {
    const n = 384, span = 3.2, columns = pattern[0].length, rows = pattern.length
    const cell = Math.min(1.95 / Math.max(columns, rows), 0.27) * n / span
    const c = document.createElement('canvas')
    c.width = c.height = n
    const g = c.getContext('2d', { willReadFrequently: true })
    const left = Math.round((n - columns * cell) / 2), top = Math.round((n - rows * cell) / 2)
    pattern.forEach((line, y) => [...line].forEach((s, x) => {
      if (s !== 'X') return
      const x0 = Math.round(left + x * cell), y0 = Math.round(top + y * cell)
      g.fillRect(x0, y0, Math.round(left + (x + 1) * cell) - x0, Math.round(top + (y + 1) * cell) - y0)
    }))
    const [inside, outside] = distances(g.getImageData(0, 0, n, n).data, n, n)
    const values = new Float32Array(n * n)
    for (let i = 0; i < n * n; i++) {
      const d = inside[i] > outside[i] ? 0.5 - Math.sqrt(inside[i]) : Math.sqrt(outside[i]) - 0.5
      values[i] = d * span / n
    }
    return upload(values, n, n)
  }

  function lettering(text, width, height, share = 0.9) {
    const k = Math.min(3, 1400 / width), w = Math.round(width * k), h = Math.round(height * k)
    const c = document.createElement('canvas')
    c.width = w
    c.height = h
    const g = c.getContext('2d', { willReadFrequently: true })
    const set = s => { g.font = `600 ${s}px ${FACE}`; g.letterSpacing = s * 0.03 + 'px' }
    set(100)
    const size = Math.min(h * 0.72, 100 * w * share / g.measureText(text).width)
    set(size)
    g.textAlign = 'center'
    g.textBaseline = 'middle'
    g.lineWidth = size * 0.07
    g.lineJoin = 'miter'
    g.miterLimit = 2
    g.fillText(text, w / 2, h / 2)
    g.strokeText(text, w / 2, h / 2)
    const at = text.indexOf('i')
    if (at > 0) {
      const left = w / 2 - g.measureText(text).width / 2 + g.measureText(text.slice(0, at)).width
      const up = g.measureText('\u0131').actualBoundingBoxAscent
      g.globalCompositeOperation = 'destination-out'
      g.fillRect(left - size * 0.03, h / 2 - up - size * 0.09, g.measureText('i').width + size * 0.03, size * 0.06)
      g.globalCompositeOperation = 'source-over'
    }
    const [inside, outside] = distances(g.getImageData(0, 0, w, h).data, w, h)
    const unit = h * 0.5, radius = size * 0.123, values = new Float32Array(w * h)
    for (let i = 0; i < w * h; i++) {
      if (inside[i] > outside[i]) {
        const x = Math.min(1, Math.sqrt(inside[i]) / radius)
        values[i] = (radius / unit) ** 2 * 1.25 * (1 - (1 - x) ** 2)
      } else values[i] = -Math.min(1, Math.sqrt(outside[i]) / unit * 2 * (radius / unit))
    }
    const r = Math.max(1, Math.round(size * 0.0125))
    for (let pass = 0; pass < 3; pass++) {
      const copy = new Float32Array(w * h)
      for (let y = 0; y < h; y++) {
        let sum = 0
        for (let x = -r; x <= r; x++) sum += values[y * w + clamp(x, 0, w - 1)]
        for (let x = 0; x < w; x++) { copy[y * w + x] = sum / (2 * r + 1); sum += values[y * w + Math.min(w - 1, x + r + 1)] - values[y * w + Math.max(0, x - r)] }
      }
      for (let x = 0; x < w; x++) {
        let sum = 0
        for (let y = -r; y <= r; y++) sum += copy[clamp(y, 0, h - 1) * w + x]
        for (let y = 0; y < h; y++) { values[y * w + x] = sum / (2 * r + 1); sum += copy[Math.min(h - 1, y + r + 1) * w + x] - copy[Math.max(0, y - r) * w + x] }
      }
    }
    return upload(values, w, h)
  }

  function put(g, x, y, W, H) {
    gl.drawArrays(gl.TRIANGLES, 0, 3)
    g.drawImage(screen, 0, screen.height - H, W, H, x, y, W, H)
  }

  function ready(W, H) {
    if (screen.width < W || screen.height < H) { screen.width = Math.max(screen.width, W); screen.height = Math.max(screen.height, H) }
    gl.viewport(0, 0, W, H)
    gl.clearColor(0, 0, 0, 0)
    gl.clear(gl.COLOR_BUFFER_BIT)
  }

  const MATERIALS = { metal: 0, ascii: 1, words: 2 }

  function object(g, o) {
    if (!gl) return
    const { x = 0, y = 0, w, h, d = 1, t = 0, light = false, shape = 'lock', material = 'metal', cell = 8, rot = [-0.42, 0.16], open = [0, 0], form = 1, flash = 0, zoom = 1, off = [0, 0], lens = 0, ptr = [-999, -999] } = o
    const W = Math.round(w * d), H = Math.round(h * d)
    ready(W, H)
    gl.useProgram(solid)
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D, typeof shape === 'string' ? null : shape)
    gl.uniform2f(S.res, w, h)
    gl.uniform1f(S.dpr, d)
    gl.uniform1f(S.t, t)
    gl.uniform1f(S.light, light ? 1 : 0)
    gl.uniform1f(S.cell, cell)
    gl.uniform1i(S.shape, shape === 'lock' ? 0 : shape === 'logo' ? 1 : 2)
    gl.uniform1i(S.mat, MATERIALS[material])
    gl.uniform2fv(S.rot, rot)
    gl.uniform2fv(S.opn, open)
    gl.uniform1f(S.form, form)
    gl.uniform1f(S.flash, flash)
    gl.uniform1f(S.zoom, zoom)
    gl.uniform2fv(S.off, off)
    gl.uniform1f(S.lens, lens)
    gl.uniform2fv(S.ptr, ptr)
    put(g, x, y, W, H)
  }

  function sheet(g, o, kind) {
    if (!gl) return
    const { x = 0, y = 0, w, h, d = 1, t = 0, light = false, texture = null, cell = 8, from = 0, to = from, ring = [0, 0, 0], ripple = [0, 0, 0, 0], a = [0, 0, 0, 0], ptr = [-999, -999], reach = 0, lens = 0 } = o
    const W = Math.round(w * d), H = Math.round(h * d)
    ready(W, H)
    gl.useProgram(surface)
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D, texture)
    gl.uniform2f(U.res, w, h)
    gl.uniform1f(U.dpr, d)
    gl.uniform1f(U.t, t)
    gl.uniform1f(U.light, light ? 1 : 0)
    gl.uniform1f(U.cell, cell)
    gl.uniform1f(U.bg, 0)
    gl.uniform1f(U.lens, lens)
    gl.uniform1f(U.matA, from)
    gl.uniform1f(U.matB, to)
    gl.uniform1i(U.kind, kind)
    gl.uniform4fv(U.a, a)
    gl.uniform4f(U.b, reach, 0, 0, 0)
    gl.uniform4fv(U.m, ripple)
    gl.uniform3fv(U.ring, ring)
    gl.uniform2fv(U.ptr, ptr)
    gl.uniform3fv(U.trail, new Float32Array(84))
    put(g, x, y, W, H)
  }

  const word = (g, o) => sheet(g, o, 1)
  const sea = (g, o) => sheet(g, { ...o, a: [o.strength ?? 0.6, 2, o.folds ?? 0, 0] }, 6)

  function mark(g, x, y, size, color, pattern = MARK) {
    const cell = size / Math.max(pattern.length, pattern[0].length)
    g.fillStyle = color
    pattern.forEach((line, r) => [...line].forEach((s, c) => {
      if (s !== 'X') return
      const x0 = Math.round(x + c * cell), y0 = Math.round(y + r * cell)
      g.fillRect(x0, y0, Math.round(x + (c + 1) * cell) - x0, Math.round(y + (r + 1) * cell) - y0)
    }))
  }

  const markSvg = (pattern = MARK, color = 'currentColor') => {
    const w = pattern[0].length, h = pattern.length
    const path = pattern.flatMap((line, y) => [...line.matchAll(/X+/g)].map(m => `M${m.index} ${y}h${m[0].length}v1h-${m[0].length}z`)).join('')
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" shape-rendering="crispEdges"><path fill="${color}" d="${path}"/></svg>`
  }

  return { gl, RAMP, MARK, DRAWINGS, FACE, MONO, clamp, mix, ease, spring, object, word, sea, mark, markSvg, drawing, lettering }
})()
