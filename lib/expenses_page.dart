import 'package:flutter/material.dart';
import 'data/local_database.dart';
import 'sales_page.dart';

class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key,required this.userId});
  final String userId;
  @override State<ExpensesPage> createState()=>_ExpensesPageState();
}
class _ExpensesPageState extends State<ExpensesPage>{
  late final local=LocalDatabase.forUser(widget.userId);
  final methods=['Pix','Débito','Crédito','Transferência','Boleto','Outro'];
  final categories=['Aluguel','Energia','Água','Internet','Transporte','Salários','Manutenção','Taxas','Impostos','Outros'];
  List<Map<String,Object?>> rows=[];
  int? business;
  bool busy=true;
  String? error;
  @override void initState(){super.initState();load();}
  Future<void> load()async{
    try{
      final id=(await local.firstBusiness())?['id'] as int?;
      if(id==null)throw StateError('Empresa não cadastrada');
      final db=await local.database;
      final entries=await db.rawQuery("SELECT category,description,method,amount_cents,created_at FROM expenses WHERE business_id=? UNION ALL SELECT 'Caixa',m.description,'Dinheiro',m.amount_cents,m.created_at FROM cash_movements m JOIN cash_sessions c ON c.id=m.session_id WHERE c.business_id=? AND m.kind='Despesa' ORDER BY created_at DESC",[id,id]);
      if(mounted)setState((){business=id;rows=entries;busy=false;error=null;});
    }catch(_){if(mounted)setState((){busy=false;error='Não foi possível carregar as despesas';});}
  }
  Future<void> add()async{
    if(busy||business==null)return;
    String category=categories.first,method=methods.first,description='',value='';
    DateTime day=DateTime.now();
    String? warning;
    final data=await showDialog<Map<String,Object?>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:const Text('Nova despesa'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(value:category,decoration:const InputDecoration(labelText:'Categoria'),items:categories.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>update(()=>category=v!)),
      DropdownButtonFormField<String>(value:method,decoration:const InputDecoration(labelText:'Pagamento'),items:methods.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>update(()=>method=v!)),
      TextField(maxLength:200,decoration:const InputDecoration(labelText:'Descrição'),onChanged:(v)=>description=v),
      TextField(keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Valor em reais'),onChanged:(v)=>value=v),
      TextButton(onPressed:()async{final d=await showDatePicker(context:ctx,initialDate:day,firstDate:DateTime(2000),lastDate:DateTime.now());if(d!=null&&ctx.mounted)update(()=>day=d);},child:Text('Data: ${day.day}/${day.month}/${day.year}')),
      const Text('Despesas em dinheiro devem ser lançadas no Controle de caixa.'),
      if(warning!=null)Text(warning!),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:(){
      final n=double.tryParse(value.trim().replaceAll(',','.'));
      if(n==null||!n.isFinite||n<0.01||n>999999999||description.trim().isEmpty){update(()=>warning='Informe descrição e valor válido');return;}
      Navigator.pop(ctx,<String,Object?>{'business_id':business,'category':category,'method':method,'description':description.trim(),'amount_cents':(n*100).round(),'created_at':day.toIso8601String()});
    },child:const Text('Salvar'))])));
    if(data==null||!mounted||busy)return;
    setState(()=>busy=true);
    try{await (await local.database).insert('expenses',data);await load();}
    catch(_){if(mounted)setState((){busy=false;error='Não foi possível salvar a despesa';});}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Despesas')),floatingActionButton:FloatingActionButton.extended(onPressed:busy||error!=null?null:add,icon:const Icon(Icons.add),label:const Text('Nova despesa')),body:busy?const Center(child:CircularProgressIndicator()):error!=null?Center(child:TextButton(onPressed:load,child:Text(error!))):ListView(padding:const EdgeInsets.fromLTRB(12,12,12,90),children:[
    Card(child:ListTile(title:const Text('Total registrado'),trailing:Text(saleMoney(rows.fold<int>(0,(a,r)=>a+(r['amount_cents'] as int)))))),
    if(rows.isEmpty)const Text('Nenhuma despesa registrada'),
    for(final r in rows)Card(child:ListTile(title:Text(r['description'].toString()),subtitle:Text("${r['category']} • ${r['method']}\n${r['created_at'].toString().split('T').first}"),trailing:Text(saleMoney(r['amount_cents'] as int)))),
  ]));
}
