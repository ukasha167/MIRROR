// Test driver, loaded into the profiling copy of Mirror only (DYLD_INSERT_LIBRARIES). It reads commands from a
// unix socket, so an idle driver is one blocked thread. It also logs when pictures and transactions reach Core Animation.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <IOSurface/IOSurface.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <sys/socket.h>
#import <sys/un.h>
#import <sys/stat.h>
#import <pthread.h>
#import <stdatomic.h>
#import <dlfcn.h>
#define CAP (1<<20)
typedef struct { double t; char k; } Mark;
static Mark *marks; static atomic_uint count;
static void mark(char k){ unsigned i=atomic_fetch_add(&count,1); if(i<CAP) marks[i]=(Mark){CACurrentMediaTime(),k}; }
static IMP oldContents, oldCommit, oldDrawable;
static void newContents(id s, SEL c, id v){ if(v && (CFGetTypeID((__bridge CFTypeRef)v)==IOSurfaceGetTypeID() || [v isKindOfClass:IOSurface.class])) mark('p'); ((void(*)(id,SEL,id))oldContents)(s,c,v); }
static void newCommit(id s, SEL c){ mark('c'); ((void(*)(id,SEL))oldCommit)(s,c); }
static id newDrawable(id s, SEL c){ mark('m'); return ((id(*)(id,SEL))oldDrawable)(s,c); }
static NSWindow *phoneWindow(void){ NSWindow *best=nil; for(NSWindow *w in NSApp.windows){ if([NSStringFromClass(w.class) containsString:@"PhoneWindow"]) best=w; } return best; }
static NSView *find(NSView *v, NSString *name){ if([NSStringFromClass(v.class) containsString:name]) return v; for(NSView *s in v.subviews){ NSView *f=find(s,name); if(f) return f; } return nil; }
static __weak NSView *known;
static NSView *surface(void){ NSView *k=known; if(k.window) return k; NSWindow *w=phoneWindow(); k=w?find(w.contentView.superview?:w.contentView,@"MirrorSurfaceView"):nil; known=k; return k; }
// The driver's own CPU time on the main thread, without what Mirror does with the event.
static uint64_t own,mirrors; static uint64_t cpu(void){ return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); }
static void give(NSView *v,NSEvent *e){ uint64_t a=cpu(); [v scrollWheel:e]; mirrors+=cpu()-a; }
static NSPoint at(NSView *v,double fx,double fy){ NSRect b=v.bounds; NSPoint p=NSMakePoint(b.size.width*fx, v.isFlipped? b.size.height*fy : b.size.height*(1-fy)); return [v convertPoint:p toView:nil]; }
static NSEvent *wheel(NSPoint inWindow,double dy,double dx,int phase){
  CGEventRef e=CGEventCreateScrollWheelEvent(NULL,kCGScrollEventUnitPixel,2,(int)dy,(int)dx);
  CGEventSetIntegerValueField(e,88,1); CGEventSetIntegerValueField(e,99,phase);
  CGEventSetIntegerValueField(e,96,(int)dy); CGEventSetIntegerValueField(e,97,(int)dx);
  // An event without a window gives its screen place as the place in the window.
  double H=NSScreen.screens[0].frame.size.height; CGEventSetLocation(e,CGPointMake(inWindow.x,H-inWindow.y));
  CGEventSetTimestamp(e,clock_gettime_nsec_np(CLOCK_UPTIME_RAW));
  NSEvent *n=[NSEvent eventWithCGEvent:e]; CFRelease(e); return n; }
static dispatch_source_t motion; static int flick,stepN;
static void stopMotion(void){ if(motion){ dispatch_source_cancel(motion); motion=nil; if(stepN>0&&stepN<28){NSView*v=surface(); if(v)[v scrollWheel:wheel(at(v,.5,.5),0,0,4)];} } }
// Flicks of 28 steps at 60 Hz, then `rest` steps in which the phone's own fling goes on. Direction turns every `turn` flicks.
static void startMotion(int px,int rest,int turn,BOOL sideways){ stopMotion(); flick=0; stepN=0;
  motion=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,DISPATCH_TIMER_STRICT,dispatch_get_main_queue());
  dispatch_source_set_timer(motion,DISPATCH_TIME_NOW,NSEC_PER_SEC/60,0);
  dispatch_source_set_event_handler(motion,^{ uint64_t t0=cpu(),m0=mirrors; NSView *v=surface(); if(!v) return; NSPoint p=at(v,.5,.5); int dir=((flick/turn)%2)?1:-1;
    if(stepN==0)give(v,wheel(p,0,0,1)); else if(stepN<27)give(v,sideways?wheel(p,0,dir*px,2):wheel(p,dir*px,0,2)); else if(stepN==27)give(v,wheel(p,0,0,4));
    if(++stepN>=28+rest){stepN=0;flick++;} own+=cpu()-t0-(mirrors-m0); });
  dispatch_resume(motion); }
static void mouse(NSEventType t,NSView *v,double x,double y,int n){ NSWindow *w=v.window; NSEvent *e=[NSEvent mouseEventWithType:t location:at(v,x,y) modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:n pressure:t==NSEventTypeLeftMouseUp?0:1];
  if(t==NSEventTypeMouseMoved)[v mouseMoved:e]; else [w sendEvent:e]; }
static void key(unichar c,unsigned short code){ NSWindow *w=phoneWindow(); NSString *s=[NSString stringWithCharacters:&c length:1];
  for(int d=0;d<2;d++){ NSEvent *e=[NSEvent keyEventWithType:d?NSEventTypeKeyUp:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:code]; [w sendEvent:e]; } }
static unsigned short codeOf(unichar c){ static const char *l="asdfhgzxcv\0bqweryt"; for(int i=0;i<18;i++) if(l[i]==c&&c) return i; switch(c){case 'o':return 31;case 'u':return 32;case 'i':return 34;case 'p':return 35;case 'l':return 37;case 'j':return 38;case 'k':return 40;case 'n':return 45;case 'm':return 46;case ' ':return 49;case 8:return 51;case 13:return 36;} return 0; }
@interface FakeDrag:NSObject @property NSPasteboard *draggingPasteboard; @property NSPoint draggingLocation; @end
@implementation FakeDrag
- (NSDragOperation)draggingSourceOperationMask{return NSDragOperationCopy;} - (id)draggingSource{return nil;} - (NSWindow*)draggingDestinationWindow{return phoneWindow();}
- (NSInteger)draggingSequenceNumber{return 1;} - (NSInteger)numberOfValidItemsForDrop{return 1;} @end
static NSWindow *cover;
static NSMenuItem *item(NSMenu *m,NSArray *path){ NSMenuItem *i=nil; for(NSString *p in path){ [m update]; i=nil; for(NSMenuItem *c in m.itemArray) if([c.title isEqualToString:p]||[c.submenu.title isEqualToString:p]){i=c;break;} if(!i) return nil; if(i.submenu) m=i.submenu; } return i; }
static NSString *run(NSArray<NSString*> *a){ NSString *c=a[0]; NSWindow *w=phoneWindow(); NSView *s=surface();
  if([c isEqual:@"menu"]){ NSMenuItem *i=item(NSApp.mainMenu,[a subarrayWithRange:NSMakeRange(1,a.count-1)]); if(!i) return @"ERR no item"; if(!i.enabled) return @"ERR disabled"; NSInteger n=[i.menu indexOfItem:i]; [i.menu performActionForItemAtIndex:n]; return @"ok"; }
  if([c isEqual:@"info"]){ NSMutableArray *o=[NSMutableArray array]; for(NSWindow *x in NSApp.windows) [o addObject:[NSString stringWithFormat:@"%@ %@ vis%d occ%d mini%d key%d full%d '%@'",NSStringFromClass(x.class),NSStringFromRect(x.frame),x.visible,(x.occlusionState&NSWindowOcclusionStateVisible)!=0,x.miniaturized,x.keyWindow,(x.styleMask&NSWindowStyleMaskFullScreen)!=0,x.title]]; [o addObject:[NSString stringWithFormat:@"active%d surface%@",NSApp.active,s?NSStringFromRect(s.frame):@"none"]]; return [o componentsJoinedByString:@" ; "]; }
  if([c isEqual:@"front"]){ [NSApp activateIgnoringOtherApps:YES]; [w makeKeyAndOrderFront:nil]; if(s)[w makeFirstResponder:s]; return w?@"ok":@"ERR no window"; }
  if([c isEqual:@"mini"]){[w miniaturize:nil];return @"ok";} if([c isEqual:@"demini"]){[w deminiaturize:nil];return @"ok";} if([c isEqual:@"close"]){[w performClose:nil];return @"ok";}
  if([c isEqual:@"cover"]){ cover=[[NSWindow alloc]initWithContentRect:NSInsetRect(w.frame,-60,-60) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO]; cover.backgroundColor=NSColor.grayColor; cover.opaque=YES; cover.releasedWhenClosed=NO; cover.level=NSFloatingWindowLevel; [cover orderFrontRegardless]; return @"ok"; }
  if([c isEqual:@"closesettings"]){ for(NSWindow *x in NSApp.windows) if(x!=w&&x.visible&&(x.styleMask&NSWindowStyleMaskTitled)&&x.canBecomeKeyWindow){[x performClose:nil];return @"ok";} return @"ERR none"; }
  if([c isEqual:@"uncover"]){ [cover orderOut:nil]; cover=nil; return @"ok"; }
  if([c isEqual:@"size"]){ NSRect f=w.frame; double W=[a[1] doubleValue],H=[a[2] doubleValue]; f.origin.y+=f.size.height-H; f.size=NSMakeSize(W,H); NSRect v=w.screen.visibleFrame; f.origin.x=MIN(f.origin.x,NSMaxX(v)-W); f.origin.y=MAX(f.origin.y,v.origin.y); f.origin.x=MAX(f.origin.x,v.origin.x);
    if([w.delegate respondsToSelector:@selector(windowWillStartLiveResize:)])[w.delegate windowWillStartLiveResize:[NSNotification notificationWithName:NSWindowWillStartLiveResizeNotification object:w]]; [w setFrame:f display:YES animate:a.count>3]; if([w.delegate respondsToSelector:@selector(windowDidEndLiveResize:)])[w.delegate windowDidEndLiveResize:[NSNotification notificationWithName:NSWindowDidEndLiveResizeNotification object:w]]; return NSStringFromRect(w.frame); }
  if([c isEqual:@"scroll"]){ if(!s) return @"ERR no surface"; startMotion([a[1] intValue],[a[2] intValue],[a[3] intValue],a.count>4); return @"ok"; }
  if([c isEqual:@"cost"]){ NSString *q=[NSString stringWithFormat:@"%.3f %.3f",own/1e6,mirrors/1e6]; own=mirrors=0; return q; }
  if([c isEqual:@"stop"]){ stopMotion(); return @"ok"; }
  if([c isEqual:@"click"]){ if(!s) return @"ERR"; double x=[a[1] doubleValue],y=[a[2] doubleValue]; NSView *v=a.count>3?w.contentView:s; mouse(NSEventTypeLeftMouseDown,v,x,y,1); dispatch_after(dispatch_time(0,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{mouse(NSEventTypeLeftMouseUp,v,x,y,1);}); return @"ok"; }
  if([c isEqual:@"hover"]){ if(!s) return @"ERR"; mouse(NSEventTypeMouseMoved,s,[a[1] doubleValue],[a[2] doubleValue],0); return @"ok"; }
  if([c isEqual:@"key"]){ key((unichar)[a[1] intValue],(unsigned short)[a[2] intValue]); return @"ok"; }
  if([c isEqual:@"type"]){ NSString *t=a[1]; int ms=[a[2] intValue]; for(NSUInteger i=0;i<t.length;i++){ unichar ch=[t characterAtIndex:i]; dispatch_after(dispatch_time(0,i*ms*NSEC_PER_MSEC),dispatch_get_main_queue(),^{key(ch,codeOf(ch));}); } return @"ok"; }
  if([c isEqual:@"drop"]){ if(!s) return @"ERR"; NSPasteboard *p=[NSPasteboard pasteboardWithUniqueName]; NSMutableArray *u=[NSMutableArray array]; for(NSUInteger i=1;i<a.count;i++)[u addObject:[NSURL fileURLWithPath:a[i]]]; [p writeObjects:u]; FakeDrag *d=[FakeDrag new]; d.draggingPasteboard=p; d.draggingLocation=at(s,.5,.5); id dd=d; NSDragOperation o=[(id<NSDraggingDestination>)s draggingEntered:dd]; BOOL k=[(id<NSDraggingDestination>)s performDragOperation:dd]; return [NSString stringWithFormat:@"op%lu took%d",(unsigned long)o,k]; }
  if([c isEqual:@"views"]){ NSMutableArray *o=[NSMutableArray array]; __block void (^walk)(NSView*,int)=nil; void (^f)(NSView*,int)=^(NSView *v,int d){ [o addObject:[NSString stringWithFormat:@"%*s%@ %@%@",d*2,"",NSStringFromClass(v.class),NSStringFromRect(v.frame),v.hiddenOrHasHiddenAncestor?@" hidden":@""]]; for(NSView *x in v.subviews) walk(x,d+1); }; walk=f; f(w.contentView,0); walk=nil; return [o componentsJoinedByString:@"\x1f"]; }
  if([c isEqual:@"remove"]){ NSView *v=find(w.contentView.superview?:w.contentView,a[1]); if(!v) return @"ERR no view"; NSString *q=[NSString stringWithFormat:@"%@ hidden%d",NSStringFromClass(v.class),v.hiddenOrHasHiddenAncestor]; [v removeFromSuperview]; return q; }
  if([c isEqual:@"badge"]){ if([a[1] isEqual:@"off"]){ Method m=class_getInstanceMethod(NSDockTile.class,@selector(display)); method_setImplementation(m,imp_implementationWithBlock(^(id s){})); return @"ok"; } return @"ERR"; }
  if([c isEqual:@"shot"]){ CGImageRef (*list)(CGRect,uint32_t,uint32_t,uint32_t)=dlsym(RTLD_DEFAULT,"CGWindowListCreateImage"); CGImageRef i=list?list(CGRectNull,8,(uint32_t)w.windowNumber,1):NULL; if(!i) return @"ERR no image"; NSBitmapImageRep *r=[[NSBitmapImageRep alloc]initWithCGImage:i]; [[r representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:a[1] atomically:YES]; CGImageRelease(i); return @"ok"; }
  return @"ERR unknown"; }
static void *serve(void *x){ @autoreleasepool{ const char *path=x; pthread_setname_np("profile.driver"); int l=socket(AF_UNIX,SOCK_STREAM,0); struct sockaddr_un u={.sun_family=AF_UNIX}; strlcpy(u.sun_path,path,sizeof u.sun_path); unlink(path); bind(l,(void*)&u,sizeof u); chmod(path,0600); listen(l,4);
  for(;;){ int f=accept(l,0,0); if(f<0) continue; @autoreleasepool{ char b[8192]; ssize_t n=read(f,b,sizeof b-1); if(n>0){ b[n]=0; NSArray *a=[@(b) componentsSeparatedByString:@"|"]; __block NSString *r=@"ERR"; 
     if([a[0] isEqual:@"frames"]){ unsigned m=MIN(atomic_load(&count),CAP); if(a.count>1){ FILE *o=fopen([a[1] UTF8String],"w"); if(o){ for(unsigned i=0;i<m;i++) fprintf(o,"%.6f,%c\n",marks[i].t,marks[i].k); fclose(o);} } atomic_store(&count,0); r=[NSString stringWithFormat:@"%u",m]; }
     else dispatch_sync(dispatch_get_main_queue(),^{ @try{ r=run(a);}@catch(NSException *e){ r=[@"ERR " stringByAppendingString:e.reason?:@"?"]; } });
     const char *o=r.UTF8String; write(f,o,strlen(o)); } close(f);} } } return 0; }
__attribute__((constructor)) static void start(void){ const char *p=getenv("MIRROR_DRIVE"); unsetenv("DYLD_INSERT_LIBRARIES"); if(!p||strcmp(getprogname(),"Mirror")) return; static char keep[256]; strlcpy(keep,p,sizeof keep); unsetenv("MIRROR_DRIVE");
  marks=calloc(CAP,sizeof(Mark));
  Method m=class_getInstanceMethod(CALayer.class,@selector(setContents:)); oldContents=method_setImplementation(m,(IMP)newContents);
  m=class_getClassMethod(CATransaction.class,@selector(commit)); oldCommit=method_setImplementation(m,(IMP)newCommit);
  m=class_getInstanceMethod(CAMetalLayer.class,@selector(nextDrawable)); oldDrawable=method_setImplementation(m,(IMP)newDrawable);
  pthread_t t; pthread_create(&t,0,serve,keep); }
