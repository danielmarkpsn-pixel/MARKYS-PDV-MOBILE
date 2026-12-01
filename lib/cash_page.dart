import 'package:flutter/material.dart';
import 'data/local_database.dart';
import 'sales_page.dart';

class CashPage extends StatefulWidget {
  const CashPage({super.key,required this.userId});
  final String userId;
  @override State<CashPage> createState()=>_CashPageState();
}
class _CashPageState extends State<CashPage>{
  late final local=LocalDatabase.forUser(widget.userId);
  int? business;
  Map<String,Object?>? session;
  List<Map<String,Object?>> movements=[];
  bool busy=true;
  String? error;
  @override void initState(){super.initState();load();}
  Future<void> load()async{
    try{
      final id=(await local.firstBusiness())?['id'] as int?;
      if(id==null)throw StateError('Cadastre a empresa');
      final db=await local.database;
      final rows=await db.query('cash_sessions',where:'business_id=? AND closed_at IS NULL',whereArgs:[id]);
      final current=rows.isEmpty?null:rows.first;
      final entries=current==null?<Map<String,Object?>>[]:await db.query('cash_movements',where:'session_id=?',whereArgs:[current['id']],orderBy:'id DESC');
      if(mounted)setState((){business=id;session=current;movements=entries;error=null;busy=false;});
    }catch(_){if(mounted)setState((){error='Não foi possível carregar o caixa';busy=false;});}
  }
  Future<void> register(String kind)async{
    if(busy||business==null)return;
    String value='',description='';
    final amount=await showDialog<int>(context:context,builder:(ctx)=>AlertDialog(title:Text(kind),content:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Valor em reais'),onChanged:(v)=>value=v),
      if(kind!='Abertura')TextField(maxLength:200,decoration:const InputDecoration(labelText:'Descrição'),onChanged:(v)=>description=v),
      const Text('Somente dinheiro em espécie.'),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:(){
      final n=double.tryParse(value.trim().replaceAll(',','.'));
      if(n==null||!n.isFinite||n<0||n>999999999)return;
      final cents=(n*100).round();
      if(kind!='Abertura'&&(cents<=0||description.trim().isEmpty))return;
      Navigator.pop(ctx,cents);
    },child:const Text('Confirmar'))]));
    if(amount==null||!mounted||busy)return;
    setState(()=>busy=true);
    try{
      final db=await local.database;
      await db.transaction((tx)async{
        final now=DateTime.now().toIso8601String();
        if(kind=='Abertura'){
          await tx.insert('cash_sessions',{'business_id':business,'opened_at':now,'opening_cents':amount});
        }else{
          final rows=await tx.query('cash_sessions',where:'business_id=? AND id=? AND closed_at IS NULL',whereArgs:[business,session?['id']]);
          if(rows.isEmpty)throw StateError('Caixa não está aberto');
          await tx.insert('cash_movements',{'session_id':rows.first['id'],'kind':kind,'amount_cents':amount,'description':description.trim(),'created_at':now});
        }
      });
      await load();
    }catch(_){if(mounted){setState(()=>busy=false);ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Não foi possível registrar a operação')));}}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Controle de caixa')),body:busy?const Center(child:CircularProgressIndicator()):error!=null?Center(child:TextButton(onPressed:load,child:Text(error!))):ListView(padding:const EdgeInsets.all(16),children:[
    if(session==null)FilledButton(onPressed:()=>register('Abertura'),child:const Text('Abrir caixa'))else...[
      Text('Caixa aberto desde ${session!['opened_at']}'),
      Text('Saldo inicial: ${saleMoney(session!['opening_cents'] as int)}'),
      const Text('Movimentações manuais — vendas ainda não incluídas neste painel.'),
      for(final kind in ['Sangria','Suprimento','Despesa'])OutlinedButton(onPressed:()=>register(kind),child:Text(kind)),
      for(final m in movements)ListTile(title:Text('${m['kind']} — ${saleMoney(m['amount_cents'] as int)}'),subtitle:Text('${m['description']}')),
    ],
  ]));
}
