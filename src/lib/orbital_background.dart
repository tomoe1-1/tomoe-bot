import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Projected geometry, not a translated screenshot. Camera follows the pointer.
class OrbitalBackdrop extends StatefulWidget {
  final Widget child;
  const OrbitalBackdrop({super.key,required this.child});
  @override State<OrbitalBackdrop> createState()=>_OrbitalBackdropState();
}
class _OrbitalBackdropState extends State<OrbitalBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController tick=AnimationController(vsync:this,duration:const Duration(seconds:40));
  Offset pointer=Offset.zero;
  @override void didChangeDependencies(){super.didChangeDependencies();if(MediaQuery.disableAnimationsOf(context)){tick.stop();}else if(!tick.isAnimating){tick.repeat();}}
  @override void dispose(){tick.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>MouseRegion(onHover:(event){
    final s=context.size;if(s!=null)setState(()=>pointer=Offset(event.localPosition.dx/s.width-.5,event.localPosition.dy/s.height-.5));
  },onExit:(_)=>setState(()=>pointer=Offset.zero),child:Stack(children:[
    const Positioned.fill(child:ColoredBox(color:Color(0xff050a10))),
    Positioned.fill(child:RepaintBoundary(child:AnimatedBuilder(animation:tick,builder:(c,_)=>CustomPaint(painter:_OrbitalPainter(tick.value,pointer))))),
    const Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(colors:[Color(0xf5050a10),Color(0xb5050a10),Color(0x18050a10)],stops:[0,.48,1])))),
    widget.child,
  ]));
}

class _OrbitalPainter extends CustomPainter {
  final double t;
  final Offset mouse;
  _OrbitalPainter(this.t,this.mouse);
  @override void paint(Canvas c,Size s){
    final center=Offset(s.width*.82+mouse.dx*18,s.height*.48+mouse.dy*14);
    final radius=math.min(s.width*.39,s.height*.64);
    final glow=Paint()..shader=ui.Gradient.radial(center,radius*1.5,[const Color(0x2221abbc),const Color(0x0a1b527b),Colors.transparent],[0,.4,1]);
    c.drawCircle(center,radius*1.5,glow);
    final angle=t*math.pi*2;
    Offset project(double lat,double lon,{double scale=1}){
      final wave=1+.035*math.sin(lon*5+lat*7+angle*2);
      final r=radius*wave*scale;
      final x=math.cos(lat)*math.cos(lon)*r;
      final y=math.sin(lat)*r*.89;
      final z=math.cos(lat)*math.sin(lon)*r;
      final a=angle*.45+mouse.dx*.12;
      final xx=x*math.cos(a)-z*math.sin(a),zz=x*math.sin(a)+z*math.cos(a);
      final perspective=2.9*radius/(2.9*radius-zz);
      return center+Offset(xx*perspective,(y+zz*.15)*perspective);
    }
    final line=Paint()..style=PaintingStyle.stroke..strokeWidth=.7;
    // Depth-separated meridians and latitudes form a slowly rotating field.
    for(var i=1;i<24;i++){
      final lat=-math.pi/2+i*math.pi/24;
      final path=Path();
      for(var j=0;j<=90;j++){
        final lon=j*math.pi*2/90;
        final p=project(lat,lon);
        if(j==0){path.moveTo(p.dx,p.dy);}else{path.lineTo(p.dx,p.dy);}
      }
      line.color=Color.lerp(const Color(0x154b7087),const Color(0x6656c8de),math.pow(math.sin(lat+angle).abs(),2).toDouble())!;
      c.drawPath(path,line);
    }
    for(var j=0;j<38;j++){
      final path=Path();
      for(var i=0;i<=50;i++){
        final p=project(-math.pi/2+i*math.pi/50,j*math.pi*2/38);
        if(i==0){path.moveTo(p.dx,p.dy);}else{path.lineTo(p.dx,p.dy);}
      }
      line.color=const Color(0x2d70a9ba);c.drawPath(path,line);
    }
    // Inclined orbit arcs and traveling light nodes.
    for(var orbit=0;orbit<3;orbit++){
      c.save();c.translate(center.dx,center.dy);c.rotate(-.65+orbit*.47+mouse.dx*.05);
      final rect=Rect.fromCenter(center:Offset.zero,width:radius*(2.5+orbit*.16),height:radius*(.72+orbit*.14));
      line..strokeWidth=1..color=Color(0x3343b2c9+orbit*0x05000000);
      c.drawOval(rect,line);
      final phase=angle*(orbit.isEven?1:-1)+orbit*2.1;
      final node=Offset(math.cos(phase)*rect.width/2,math.sin(phase)*rect.height/2);
      c.drawCircle(node,8,Paint()..color=const Color(0x444ae2ee)..maskFilter=const MaskFilter.blur(BlurStyle.normal,8));
      c.drawCircle(node,2,Paint()..color=const Color(0xffa4edf4));c.restore();
    }
    // Quiet deterministic star field; each particle has its own phase.
    final random=math.Random(61);
    for(var i=0;i<85;i++){
      final x=random.nextDouble()*s.width,y=random.nextDouble()*s.height;
      final pulse=.08+.24*(.5+.5*math.sin(angle*2+i*1.7));
      c.drawCircle(Offset(x+math.sin(angle+i)*3,y+math.cos(angle*.5+i)*5),i%11==0?1.6:.7,Paint()..color=const Color(0xff8ec2ce).withValues(alpha:pulse));
    }
  }
  @override bool shouldRepaint(covariant _OrbitalPainter old)=>old.t!=t||old.mouse!=mouse;
}
