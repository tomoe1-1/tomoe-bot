import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api.dart';
import 'orbital_background.dart';

class WireBackdrop extends StatelessWidget {
  final Widget child;
  const WireBackdrop({super.key, required this.child});
  @override
  Widget build(BuildContext c) => OrbitalBackdrop(child:child);
}

class BootGate extends StatefulWidget {
  final Widget child;
  final VoidCallback? onEnter;
  const BootGate({super.key,required this.child,this.onEnter});
  @override State<BootGate> createState()=>_BootGateState();
}

class _BootGateState extends State<BootGate> with SingleTickerProviderStateMixin {
  late final AnimationController clock=AnimationController(vsync:this,duration:const Duration(seconds:4))..repeat();
  int stage=-1;
  bool done=false,working=false;
  String service='正在检测本地服务',catalog='正在读取任务目录';
  Timer? brandTimer;
  final api=BotApi('http://127.0.0.1:22300');
  static const zh=['系统自检','连接本地工作台','确认当前会话','读取模型状态','同步任务目录','欢迎进入 TOMOE-BOT'];
  static const en=['SYSTEM SELF-CHECK','LOCAL WORKSPACE','SESSION VERIFICATION','MODEL CONNECTION','TASK CATALOG','WELCOME TO TOMOE-BOT'];
  @override void initState(){super.initState();brandTimer=Timer(const Duration(milliseconds:1500),(){if(mounted)setState(()=>stage=0);});}
  @override void dispose(){brandTimer?.cancel();clock.dispose();api.close();super.dispose();}
  void enter(){if(mounted){setState(()=>done=true); widget.onEnter?.call();}}
  Future<void> next() async {
    if(working||done)return;
    if(stage<2){brandTimer?.cancel();setState(()=>stage=(stage+1).clamp(0,2));return;}
    if(stage==5){enter();return;}
    setState((){stage=3;working=true;});
    try {final r=await api.request('/health');service='${r['model']??'本地模型'} · ${r['status']??'已连接'}';}
    catch(e){service='服务暂未连接，可进入后重试';}
    if(!mounted||done)return;
    setState(()=>stage=4);
    try {final r=await api.request('/game/tasks');catalog='已读取 ${(r['tasks'] as List? ?? []).length} 项任务';}
    catch(e){catalog='任务目录暂不可用，进入后可重连';}
    if(!mounted||done)return;
    setState((){stage=5;working=false;});
  }

  @override Widget build(BuildContext context) => Stack(children:[
    widget.child,
    if(!done) Positioned.fill(child:Material(color:const Color(0xff0c0d10),child:CallbackShortcuts(bindings:{
      const SingleActivator(LogicalKeyboardKey.enter):next,
      const SingleActivator(LogicalKeyboardKey.space):next,
      const SingleActivator(LogicalKeyboardKey.escape):enter,
    },child:Focus(autofocus:true,child:AnimatedBuilder(animation:clock,builder:(context,_) {
      final reduced=MediaQuery.disableAnimationsOf(context);
      return Stack(children:[
        Positioned.fill(child:CustomPaint(painter:BootGrid(reduced?0:clock.value))),
        if(stage<0) Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
          const TomoeMark(size:100),const SizedBox(height:26),const Text('TOMOE-BOT',style:TextStyle(fontSize:34,fontWeight:FontWeight.w700,letterSpacing:8)),
          const SizedBox(height:12),Text('L O C A L   I N T E L L I G E N C E',style:TextStyle(color:Colors.white.withValues(alpha:.45),fontSize:12))]))
        else ...[
          Positioned(left:42,top:34,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('TOMOE-BOT',style:TextStyle(fontSize:32,fontWeight:FontWeight.w800,letterSpacing:1)),
            const Text('LOCAL INTELLIGENCE',style:TextStyle(fontSize:12,fontWeight:FontWeight.w600)),
            const Text('MODEL WORKSTATION',style:TextStyle(fontSize:24,letterSpacing:1.5)),
            const SizedBox(height:36),const Text('TOMOE-BOT  ·  LOCAL MULTI-INSTANCE WORKSTATION',style:TextStyle(fontFamily:'Consolas',color:Colors.white38,fontSize:11,letterSpacing:2)),
            const SizedBox(height:14),Row(children:List.generate(6,(i)=>Container(width:30,height:2,margin:const EdgeInsets.only(right:6),color:i<=stage?const Color(0xff6b9eff):Colors.white24))),
          ])),
          Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:650),child:Padding(padding:const EdgeInsets.symmetric(horizontal:24),child:Column(mainAxisSize:MainAxisSize.min,children:[
            AnimatedSwitcher(duration:Duration(milliseconds:reduced?0:550),transitionBuilder:(w,a)=>FadeTransition(opacity:a,child:SlideTransition(position:Tween(begin:const Offset(0,.12),end:Offset.zero).animate(a),child:w)),
              child:Column(key:ValueKey(stage),children:[RevealText(zh[stage]),
                const SizedBox(height:8),Text(en[stage],textAlign:TextAlign.center,style:const TextStyle(fontFamily:'Consolas',letterSpacing:5,color:Colors.white60,fontSize:12))])),
            const Divider(height:38),
            if(stage==0) const Text('前端资源已就绪\n即将检查本地模型与任务服务',textAlign:TextAlign.center,style:TextStyle(color:Colors.white54,height:1.8)),
            if(stage==1) const Text('本地服务  127.0.0.1:22300\n仅打开工作台，不自动启动游戏任务',textAlign:TextAlign.center,style:TextStyle(color:Colors.white54,height:1.8)),
            if(stage==2) const Text('会话名称    TOMOE LOCAL\n目标实例    自动检测本机模拟器\n运行方式    目标待确认 · 默认暂停',textAlign:TextAlign.center,style:TextStyle(fontFamily:'Consolas',color:Colors.white70,height:2)),
            if(stage==3||stage==4) const Padding(padding:EdgeInsets.all(20),child:CircularProgressIndicator(strokeWidth:1.5)),
            if(stage==5)...[const TomoeMark(size:64),const SizedBox(height:18),Text(service,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white60)),const SizedBox(height:8),Text(catalog,style:const TextStyle(color:Colors.white54))],
            const SizedBox(height:30),
            if(!working) OutlinedButton(onPressed:next,style:OutlinedButton.styleFrom(shape:const RoundedRectangleBorder(),side:const BorderSide(color:Colors.white54),padding:const EdgeInsets.symmetric(horizontal:28,vertical:14)),child:Text(stage==2?'确认会话  CONFIRM SESSION':stage==5?'进入工作台  ENTER WORKSPACE':'继续  CONTINUE',style:const TextStyle(letterSpacing:2,color:Colors.white))),
            if(!working) const Padding(padding:EdgeInsets.only(top:14),child:Text('按 Enter / Space，或点击按钮继续',style:TextStyle(color:Colors.white38,fontSize:12))),
          ])))),
          Positioned(left:42,bottom:48,child:Text('[ 0${stage+1} / 06 ]  ${en[stage]}',style:const TextStyle(fontFamily:'Consolas',fontSize:11,color:Colors.white54,letterSpacing:2))),
          const Positioned(right:42,bottom:48,child:Text('POWERED BY LOCAL MODELS  ━',style:TextStyle(fontFamily:'Consolas',fontSize:11,color:Colors.white60,letterSpacing:2))),
          Positioned(bottom:22,left:MediaQuery.sizeOf(context).width*.33,right:MediaQuery.sizeOf(context).width*.33,child:LinearProgressIndicator(value:(stage+1)/6,minHeight:2,color:Colors.white70,backgroundColor:Colors.white10)),
        ],
        Positioned(top:32,right:32,child:TextButton(onPressed:enter,child:const Text('SKIP  ▸',style:TextStyle(color:Colors.white54,fontFamily:'Consolas',letterSpacing:3)))),
      ]);
    }))))),
  ]);
}

class TomoeMark extends StatelessWidget {
  final double size;
  const TomoeMark({super.key,this.size=64});
  @override Widget build(BuildContext c)=>Image.asset('assets/brand-mark.png',width:size,height:size,errorBuilder:(_,e,s)=>CustomPaint(size:Size.square(size),painter:_Mark()));
}

class RevealText extends StatelessWidget {
  final String text;
  const RevealText(this.text,{super.key});
  @override Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween:Tween(begin:0,end:1),duration:Duration(milliseconds:MediaQuery.disableAnimationsOf(context)?0:750),
    builder:(c,value,_)=>Stack(alignment:Alignment.center,children:[
      ExcludeSemantics(child:RichText(textAlign:TextAlign.center,text:TextSpan(text:text,style:const TextStyle(fontSize:34,fontWeight:FontWeight.w300,letterSpacing:8,color:Colors.transparent)))),
      Text(text.substring(0,(text.length*value).ceil()),textAlign:TextAlign.center,style:const TextStyle(fontSize:34,fontWeight:FontWeight.w300,letterSpacing:8)),
    ]));
}
class _Mark extends CustomPainter {
  @override void paint(Canvas canvas,Size size){
    canvas.translate(size.width/2,size.height/2);
    final p=Paint()..color=Colors.white;
    for(var i=0;i<3;i++){
      canvas.save();canvas.rotate(i*math.pi*2/3);
      final s=size.width;
      canvas.drawCircle(Offset(0,-s*.24),s*.145,p);
      final path=Path()..moveTo(-s*.14,-s*.24)..cubicTo(-s*.42,-s*.11,-s*.39,s*.24,-s*.04,s*.39)..cubicTo(-s*.19,s*.19,-s*.2,-s*.03,0,-s*.10)..close();
      canvas.drawPath(path,p);canvas.restore();
    }
  }
  @override bool shouldRepaint(covariant _Mark old)=>false;
}

class BootGrid extends CustomPainter {
  final double t;
  BootGrid(this.t);
  @override void paint(Canvas canvas,Size s){
    final p=Paint()..style=PaintingStyle.stroke..strokeWidth=.7..color=Colors.white.withValues(alpha:.07);
    for(final x in [.05,.15,.60,.76,.80,.96]) canvas.drawRect(Rect.fromLTWH(s.width*x,16,s.width*.10,s.height-32),p);
    p.color=Colors.white.withValues(alpha:.025);
    for(double y=0;y<s.height;y+=4)canvas.drawLine(Offset(0,y),Offset(s.width,y),p);
    final y=s.height*t;
    canvas.drawRect(Rect.fromLTWH(0,y-28,s.width,56),Paint()..shader=const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,Color(0x12b7caff),Colors.transparent]).createShader(Rect.fromLTWH(0,y-28,s.width,56)));
    p.color=Colors.white24;
    for(final x in [24.0,s.width-24])for(final y in [24.0,s.height-24]){
      final dx=x<50?18.0:-18.0;final dy=y<50?18.0:-18.0;
      canvas.drawLine(Offset(x,y),Offset(x+dx,y),p);canvas.drawLine(Offset(x,y),Offset(x,y+dy),p);
    }
  }
  @override bool shouldRepaint(covariant BootGrid old)=>old.t!=t;
}
