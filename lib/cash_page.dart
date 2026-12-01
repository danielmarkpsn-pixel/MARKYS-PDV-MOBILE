import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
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
  Map<String,int> totals={};
  List<Map<String,Object?>> history=[];
  int expected=0;
  bool busy=true;
  String? error;
  @override void initState(){super.initState();load();}
  Future<Map<String,int>> summarize(DatabaseExecutor db,Map<String,Object?> current,String end)async{
    final id=current['business_id'],start=current['opened_at'];
    final result=<String,int>{'Dinheiro':0,'Pix':0,'Débito':0,'Crédito':0,'Fiado':0};
    final rows=await db.rawQuery("SELECT p.method,SUM(p.amount) AS total FROM sale_payments p JOIN sales s ON s.id=p.sale_id WHERE s.business_id=? AND s.created_at>=? AND s.created_at<=? AND (s.cancelled_at IS NULL OR s.cancelled_at>?) GROUP BY p.method",[id,start,end,end]);
    final receipts=await db.rawQuery("SELECT r.method,SUM(r.amount) AS total FROM debt_receipts r JOIN sales s ON s.id=r.sale_id WHERE s.business_id=? AND r.created_at>=? AND r.created_at<=? GROUP BY r.method",[id,start,end]);
    for(final r in [...rows,...receipts]){final key=r['method'] as String;result[key]=(result[key]??0)+(r['total'] as int);}
    final cancellations=await db.rawQuery("SELECT p.method,SUM(p.amount) AS total FROM sale_payments p JOIN sales s ON s.id=p.sale_id WHERE s.business_id=? AND s.created_at<? AND s.cancelled_at>=? AND s.cancelled_at<=? GROUP BY p.method",[id,start,start,end]);
    for(final r in cancellations){final key=r['method'] as String;result[key]=(result[key]??0)-(r['total'] as int);}
    return result;
  }
  int balance(Map<String,Object?> current,Map<String,int> sums,List<Map<String,Object?>> entries)=>
    (current['opening_cents'] as int)+(sums['Dinheiro']??0)+entries.fold<int>(0,(a,m)=>a+(m['kind']=='Suprimento'?1:-1)*(m['amount_cents'] as int));
  Future<void> load()async{
    try{
      final id=(await local.firstBusiness())?['id'] as int?;
      if(id==null)throw StateError('Cadastre a empresa');
      final db=await local.database;
      final rows=await db.query('cash_sessions',where:'business_id=? AND closed_at IS NULL',whereArgs:[id]);
      final current=rows.isEmpty?null:rows.first;
      final entries=current==null?<Map<String,Object?>>[]:await db.query('cash_movements',where:'session_id=?',whereArgs:[current['id']],orderBy:'id DESC');
      final sums=current==null?<String,int>{}:await summarize(db,current,DateTime.now().toIso8601String());
      final past=await db.query('cash_sessions',where:'business_id=? AND closed_at IS NOT NULL',whereArgs:[id],orderBy:'id DESC',limit:100);
      if(mounted)setState((){business=id;session=current;movements=entries;totals=sums;history=past;expected=current==null?0:balance(current,sums,entries);error=null;busy=false;});
    }catch(_){if(mounted)setState((){error='Não foi possível carregar o caixa';busy=false;});}
  }
  Future<void> register(String kind)async{
    if(busy||business==null)return;
    String value='',description='';
    final amount=await showDialog<int>(context:context,builder:(ctx)=>AlertDialog(title:Text(kind),content:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Valor em reais'),onChanged:(v)=>value=v),
      if(kind!='Abertura'&&kind!='Fechamento')TextField(maxLength:200,decoration:const InputDecoration(labelText:'Descrição'),onChanged:(v)=>description=v),
      if(kind=='Fechamento')Text('Saldo esperado: ${saleMoney(expected)}'),
      const Text('Somente dinheiro em espécie.'),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:(){
      final n=double.tryParse(value.trim().replaceAll(',','.'));
      if(n==null||!n.isFinite||n<0||n>999999999)return;
      final cents=(n*100).round();
      if(kind!='Abertura'&&kind!='Fechamento'&&(cents<=0||description.trim().isEmpty))return;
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
          if(kind=='Fechamento'){
            final current=rows.first;
            final sums=await summarize(tx,current,now);
            final entries=await tx.query('cash_movements',where:'session_id=?',whereArgs:[current['id']]);
            final calculated=balance(current,sums,entries);
            await tx.update('cash_sessions',{'closed_at':now,'expected_cents':calculated,'counted_cents':amount},where:'id=? AND closed_at IS NULL',whereArgs:[current['id']]);
            return;
          }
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
      Text('Dinheiro esperado: ${saleMoney(expected)}'),
      for(final e in totals.entries)ListTile(title:Text(e.key),trailing:Text(saleMoney(e.value))),
      const Text('Cancelamentos registrados são tratados como estorno na forma original. Confira os valores efetivamente devolvidos.'),
      FilledButton(onPressed:()=>register('Fechamento'),child:const Text('Fechar caixa')),
      for(final kind in ['Sangria','Suprimento','Despesa'])OutlinedButton(onPressed:()=>register(kind),child:Text(kind)),
      for(final m in movements)ListTile(title:Text('${m['kind']} — ${saleMoney(m['amount_cents'] as int)}'),subtitle:Text('${m['description']}')),
    ],
    const Divider(),
    const Text('Histórico de fechamentos'),
    for(final h in history)ListTile(title:Text('Caixa #${h['id']}'),subtitle:Text('${h['closed_at']} — Contado: ${saleMoney(h['counted_cents'] as int)}'),trailing:Text('Diferença: ${saleMoney((h['counted_cents'] as int)-(h['expected_cents'] as int))}')),
  ]));
}
