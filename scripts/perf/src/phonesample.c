// Samples /proc on the phone to a file. usage: phonesample <out> <period ms> <seconds>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
#include <unistd.h>
#include <fcntl.h>
#include <time.h>
#include <ctype.h>
#include <sys/prctl.h>
#include <sys/resource.h>
static FILE *o; static char b[65536];
static int rd(const char*p){ int f=open(p,O_RDONLY|O_CLOEXEC); if(f<0) return 0; int n=0,r; while(n<(int)sizeof b-1&&(r=read(f,b+n,sizeof b-1-n))>0) n+=r; close(f); b[n]=0; return n; }
static double now(int c){ struct timespec t; clock_gettime(c,&t); return t.tv_sec+t.tv_nsec/1e9; }
static const char *key[]={"scrcpy","dev.mirror","surfaceflinger","media.c2","media.swcodec","audioserver","audio.service","system_server","adbd","composer","systemui","com.android.settings","calculator","documentsui","nbu.files","photos","power.stats","phonesample","perfetto","traced",0};
static const char *deep[]={"scrcpy","dev.mirror","surfaceflinger","media.c2",0};
typedef struct{int pid;char nm[72];int key,deep;}P; static P ps[4096]; static int np;
static int has(const char*s,const char**l){ for(;*l;l++) if(strstr(s,*l)) return 1; return 0; }
static void scan(void){ DIR*d=opendir("/proc"); struct dirent*e; np=0; while((e=readdir(d))&&np<4096){ if(!isdigit(e->d_name[0])) continue; char p[64]; P*x=&ps[np]; x->pid=atoi(e->d_name); snprintf(p,64,"/proc/%d/cmdline",x->pid); int n=rd(p); if(n<=0) continue; for(int i=0;i<n-1;i++) if(!b[i]) b[i]=' '; 
  if(strstr(b,"com.genymobile.scrcpy")) strcpy(x->nm,"scrcpy"); else if(strstr(b,"dev.mirror.helper")) strcpy(x->nm,"dev.mirror.helper"); else { char*s=strtok(b," "); if(!s) continue; if(*s=='/'){ s=strrchr(s,'/')+1; } strlcpy(x->nm,s,72);} x->key=has(x->nm,key); x->deep=has(x->nm,deep); np++; } closedir(d); }
static void stat1(P*x){ char p[64]; snprintf(p,64,"/proc/%d/stat",x->pid); if(!rd(p)) return; char*s=strrchr(b,')'); if(!s) return; unsigned long mi,ma,ut,st; long th,rss; unsigned long long start; if(sscanf(s+2,"%*c %*d %*d %*d %*d %*d %*u %lu %*u %lu %*u %lu %lu %*d %*d %*d %*d %ld %*d %llu %*u %ld",&mi,&ma,&ut,&st,&th,&start,&rss)!=7) return; fprintf(o,"p %d %lu %lu %lu %lu %ld %ld %s\n",x->pid,ut,st,mi,ma,th,rss*4,x->nm); }
int main(int c,char**v){ o=fopen(v[1],"w"); int per=atoi(v[2]); double end=now(CLOCK_BOOTTIME)+atoi(v[3]); scan(); int every=5000/per; double next=now(CLOCK_BOOTTIME); char p[128];
 for(long t=0;now(CLOCK_BOOTTIME)<end;t++){ int full=t%every==0; if(t%(every>2?2:1)==0) scan(); fprintf(o,"T %.6f %.6f %d\n",now(CLOCK_REALTIME),now(CLOCK_BOOTTIME),full);
  for(int i=0;i<np;i++){ P*x=&ps[i]; if(x->key||full) stat1(x); if(x->deep){ snprintf(p,128,"/proc/%d/task",x->pid); DIR*d=opendir(p); struct dirent*e; if(d){ while((e=readdir(d))){ if(!isdigit(e->d_name[0])) continue; char nm[64]=""; snprintf(p,128,"/proc/%d/task/%s/comm",x->pid,e->d_name); int n=rd(p); if(n>1){b[n-1]=0;strlcpy(nm,b,64);} for(char*q=nm;*q;q++) if(*q==' ')*q='_'; snprintf(p,128,"/proc/%d/task/%s/schedstat",x->pid,e->d_name); if(rd(p)){ unsigned long long a,w,k; if(sscanf(b,"%llu %llu %llu",&a,&w,&k)==3) fprintf(o,"t %d %s %llu %llu %llu %s\n",x->pid,e->d_name,a,w,k,nm);} } closedir(d);} 
     snprintf(p,128,"/proc/%d/io",x->pid); if(rd(p)){ unsigned long long a[6]; if(sscanf(b,"rchar: %llu wchar: %llu syscr: %llu syscw: %llu read_bytes: %llu write_bytes: %llu",a,a+1,a+2,a+3,a+4,a+5)==6) fprintf(o,"i %d %llu %llu %llu %llu %llu %llu\n",x->pid,a[0],a[1],a[2],a[3],a[4],a[5]); }
     if(full){ snprintf(p,128,"/proc/%d/smaps_rollup",x->pid); if(rd(p)){ long g[5]={0}; const char*k[]={"\nPss:","\nPss_Anon:","\nPss_File:","\nSwapPss:","\nRss:"}; for(int j=0;j<5;j++){char*q=strstr(b,k[j]); if(q) g[j]=atol(q+strlen(k[j]));} fprintf(o,"m %d %ld %ld %ld %ld %ld\n",x->pid,g[0],g[1],g[2],g[3],g[4]); } } }
   if(full&&x->key){ snprintf(p,128,"/sys/devices/platform/28000000.mali/kprcs/%d/total_gpu_mem",x->pid); if(rd(p)) fprintf(o,"g %d %lld\n",x->pid,atoll(b)); } }
  if(rd("/proc/stat")){ char*n=strchr(b,'\n'); if(n)*n=0; fprintf(o,"C %s\n",b); } 
  if(rd("/proc/net/dev")) for(char*l=strtok(b,"\n");l;l=strtok(0,"\n")){ char nm[32]; unsigned long long r,rp,w,wp; if(sscanf(l," %31[^:]: %llu %llu %*u %*u %*u %*u %*u %*u %llu %llu",nm,&r,&rp,&w,&wp)==5&&(r||w)) fprintf(o,"n %s %llu %llu %llu %llu\n",nm,r,rp,w,wp); }
  if(rd("/sys/devices/platform/28000000.mali/cur_freq")) fprintf(o,"q %ld\n",atol(b));
  if(full){ const int pol[]={0,4,6}; for(int i=0;i<3;i++){ snprintf(p,128,"/sys/devices/system/cpu/cpufreq/policy%d/stats/time_in_state",pol[i]); if(rd(p)){ for(char*q=b;*q;q++) if(*q=='\n')*q=','; fprintf(o,"f %d %s\n",pol[i],b);} } if(rd("/proc/diskstats")) for(char*l=strtok(b,"\n");l;l=strtok(0,"\n")){ char nm[32]; unsigned long long rs,ws; if(sscanf(l,"%*d %*d %31s %*u %*u %llu %*u %*u %*u %llu",nm,&rs,&ws)==3&&!strncmp(nm,"sd",2)&&strlen(nm)==3&&(rs||ws)) fprintf(o,"d %s %llu %llu\n",nm,rs,ws); } }
  fflush(o); next+=per/1000.0; double w=next-now(CLOCK_BOOTTIME); if(w>0) usleep(w*1e6); } fprintf(o,"E\n"); fclose(o); }
