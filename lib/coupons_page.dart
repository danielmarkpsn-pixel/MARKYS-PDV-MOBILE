import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Coupons {
  static Future<Map<String,dynamic>> load(String user) async {
    final p=await SharedPreferences.getInstance();
    return Map<String,dynamic>.from(jsonDecode(p.getString('coupons_$user')??'{}') as Map);
  }
  static Future<void> save(String user,Map<String,dynamic> data) async {
    if(!await (await SharedPreferences.getInstance()).setString('coupons_$user',jsonEncode(data)))throw StateError('Falha ao salvar');
  }
  static Future<int?> discount(String user,String code,int subtotal) async {
    final c=(await load(user))[code.trim().toUpperCase()];
    if(c is! Map || c['active']!=true || DateTime.now().millisecondsSinceEpoch >= (c['until'] as int))return null;
    final value=c['value'] as int;
    final amount=c['percent']==true?(subtotal*value/10000).round():value;
    return amount.clamp(0,subtotal).toInt();
  }
}
class CouponsPage extends StatefulWidget {
  final String userId;
  const CouponsPage({super.key,required this.userId});
  @override State<CouponsPage> createState()=>_CouponsPageState();
}
class _CouponsPageState extends State<CouponsPage>{
  Map<String,dynamic> data={};
  bool busy=true;
  @override void initState(){super.initState();reload();}
  Future<void> reload()async{try{final d=await Coupons.load(widget.userId);if(mounted)setState(()=>data=d);}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> persist(Map<String,dynamic> next)async{
    setState(()=>busy=true);
    try{await Coupons.save(widget.userId,next);if(mounted)setState(()=>data=next);}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Não foi possível salvar o cupom')));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> edit([String? existing])async{
    final old=data[existing];
    final code=TextEditingController(text:existing??''),value=TextEditingController(text:old==null?'':((old['value'] as int)/100).toStringAsFixed(2));
    bool percent=old==null||old['percent']==true;
    DateTime day=old==null?DateTime.now().add(const Duration(days:30)):DateTime.fromMillisecondsSinceEpoch(old['until'] as int).subtract(const Duration(milliseconds:1));
    String? error;
    try{
      final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,change)=>AlertDialog(title:const Text('Cupom de desconto'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:code,enabled:existing==null,decoration:const InputDecoration(labelText:'Código')),
        SwitchListTile(title:const Text('Desconto percentual'),value:percent,onChanged:(v)=>change(()=>percent=v)),
        TextField(controller:value,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:percent?'Percentual (%)':'Valor em reais')),
        TextButton(onPressed:()async{final now=DateTime.now();final picked=await showDatePicker(context:ctx,initialDate:day.isBefore(now)?now:day,firstDate:DateTime(now.year,now.month,now.day),lastDate:DateTime(now.year+10));if(picked!=null&&ctx.mounted)change(()=>day=picked);},child:Text('Validade: ${day.day}/${day.month}/${day.year}')),
        if(error!=null)Text(error!),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:(){
        final k=code.text.trim().toUpperCase(),v=double.tryParse(value.text.replaceAll(',','.'));
        if(!RegExp(r'^[A-Z0-9_-]{2,24}$').hasMatch(k)||existing==null&&data.containsKey(k)||v==null||!v.isFinite||v<0.01||v>(percent?100:999999)){change(()=>error='Confira código único e valor do desconto');return;}
        Navigator.pop(ctx,true);
      },child:const Text('Salvar'))])));
      if(ok==true&&mounted){final k=code.text.trim().toUpperCase();await persist({...data,k:{'percent':percent,'value':(double.parse(value.text.replaceAll(',','.'))*100).round(),'until':DateTime(day.year,day.month,day.day+1).millisecondsSinceEpoch,'active':old==null||old['active']==true}});}
    }finally{code.dispose();value.dispose();}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Cupons')),floatingActionButton:FloatingActionButton(onPressed:busy?null:()=>edit(),child:const Icon(Icons.add)),body:busy?const Center(child:CircularProgressIndicator()):data.isEmpty?const Center(child:Text('Nenhum cupom cadastrado')):ListView(children:[for(final e in data.entries)ListTile(title:Text(e.key),subtitle:Text('${(e.value['value']/100).toStringAsFixed(2)} ${e.value['percent']==true?'%':'reais'}'),onTap:()=>edit(e.key),trailing:Switch(value:e.value['active']==true,onChanged:(v)=>persist({...data,e.key:{...Map<String,dynamic>.from(e.value as Map),'active':v}})))]));
}
