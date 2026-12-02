import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'data/local_database.dart';
import 'sales_page.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key,required this.userId});
  final String userId;
  @override
  State<ReportsPage> createState()=>_ReportsPageState();
}
class _ReportsPageState extends State<ReportsPage>{
  late final local=LocalDatabase.forUser(widget.userId);
  DateTimeRange range=DateTimeRange(start:DateTime(DateTime.now().year,DateTime.now().month),end:DateTime.now());
  List<Map<String,Object?>> sales=[],items=[],payments=[];
  int cost=0,unknown=0,expenses=0;
  bool busy=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    setState(()=>busy=true);
    try{
      final id=(await local.firstBusiness())?['id'];
      final db=await local.database;
      final start=DateTime(range.start.year,range.start.month,range.start.day).toIso8601String();
      final end=DateTime(range.end.year,range.end.month,range.end.day+1).toIso8601String();
      const condition="s.business_id=? AND s.status='Concluída' AND s.created_at>=? AND s.created_at<?";
      final args=[id,start,end];
      final s=await db.rawQuery('SELECT s.* FROM sales s WHERE $condition ORDER BY s.created_at DESC',args);
      final i=await db.rawQuery('SELECT p.name,SUM(i.quantity) AS quantity,SUM(i.quantity*i.price_cents) AS gross FROM sale_items i JOIN sales s ON s.id=i.sale_id JOIN products p ON p.id=i.product_id WHERE $condition GROUP BY p.id ORDER BY quantity DESC',args);
      final p=await db.rawQuery('SELECT p.method,SUM(p.amount) AS amount FROM sale_payments p JOIN sales s ON s.id=p.sale_id WHERE $condition GROUP BY p.method ORDER BY amount DESC',args);
      final costs=(await db.rawQuery('SELECT COALESCE(SUM(i.quantity*i.cost_cents),0) AS cost, COALESCE(SUM(CASE WHEN i.cost_cents IS NULL THEN 1 ELSE 0 END),0) AS unknown FROM sale_items i JOIN sales s ON s.id=i.sale_id WHERE $condition',args)).first;
      final spending=(await db.rawQuery("SELECT COALESCE(SUM(m.amount_cents),0) AS total FROM cash_movements m JOIN cash_sessions c ON c.id=m.session_id WHERE c.business_id=? AND m.kind='Despesa' AND m.created_at>=? AND m.created_at<?",args)).first;
      final other=(await db.rawQuery('SELECT COALESCE(SUM(amount_cents),0) AS total FROM expenses WHERE business_id=? AND created_at>=? AND created_at<?',args)).first;
      if(mounted)setState((){sales=s;items=i;payments=p;cost=costs['cost'] as int;unknown=costs['unknown'] as int;expenses=(spending['total'] as int)+(other['total'] as int);error=null;});
    }catch(_){if(mounted)setState(()=>error='Não foi possível gerar o relatório');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  String date(DateTime d)=>'${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';
  Future<void> export() async{
    try{
      final dir=await getTemporaryDirectory();
      final file=File('${dir.path}/vendas_markys.csv');
      final lines=['Venda;Data;Total (R\$);Desconto (R\$)',...sales.map((s)=>"${s['id']};${s['created_at']};${((s['total_cents'] as int)/100).toStringAsFixed(2).replaceAll('.',',')};${((s['discount_cents'] as int)/100).toStringAsFixed(2).replaceAll('.',',')}")];
      String money(int n)=>(n/100).toStringAsFixed(2).replaceAll('.',',');
      final total=sales.fold<int>(0,(a,s)=>a+(s['total_cents'] as int));
      lines.addAll(['','Indicador;Valor (R\$)','Início;${date(range.start)}','Fim;${date(range.end)}','Faturamento;${money(total)}','Custo registrado;${money(cost)}','Despesas;${money(expenses)}','Lucro bruto;${unknown==0?money(total-cost):"Indisponível"}','Resultado após despesas;${unknown==0?money(total-cost-expenses):"Indisponível"}','Itens sem custo histórico;$unknown']);
      await file.writeAsString('\uFEFF${lines.join('\r\n')}');
      await Share.shareXFiles([XFile(file.path)],text:'Relatório de vendas MARKYS');
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Falha ao compartilhar relatório')));}
  }
  @override
  Widget build(BuildContext context){
    final total=sales.fold<int>(0,(a,s)=>a+(s['total_cents'] as int));
    final daily=<String,int>{};
    for(final s in sales.reversed){final day=s['created_at'].toString().split('T').first;daily[day]=(daily[day]??0)+(s['total_cents'] as int);}
    final peak=daily.values.fold<int>(1,(a,b)=>a>b?a:b);
    final discount=sales.fold<int>(0,(a,s)=>a+(s['discount_cents'] as int));
    return Scaffold(appBar:AppBar(title:const Text('Estatísticas'),actions:[IconButton(onPressed:busy||error!=null?null:export,icon:const Icon(Icons.share),tooltip:'Exportar CSV')]),body:ListView(padding:const EdgeInsets.all(12),children:[
      OutlinedButton.icon(onPressed:busy?null:()async{final r=await showDateRangePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime.now(),initialDateRange:range);if(r!=null&&mounted){setState(()=>range=r);await load();}},icon:const Icon(Icons.date_range),label:Text('${date(range.start)} a ${date(range.end)}')),
      if(busy)const LinearProgressIndicator() else if(error!=null)TextButton(onPressed:load,child:Text(error!)) else ...[
        Card(child:Column(children:[ListTile(title:const Text('Vendas líquidas de descontos'),trailing:Text(saleMoney(total))),ListTile(title:const Text('Vendas concluídas'),trailing:Text('${sales.length}')),ListTile(title:const Text('Ticket médio'),trailing:Text(saleMoney(sales.isEmpty?0:(total/sales.length).round()))),ListTile(title:const Text('Descontos'),trailing:Text(saleMoney(discount)))])),
        Card(child:Column(children:[
          ListTile(title:const Text('Custo registrado das mercadorias'),trailing:Text(saleMoney(cost))),
          ListTile(title:const Text('Despesas registradas'),trailing:Text(saleMoney(expenses))),
          ListTile(title:const Text('Lucro bruto'),trailing:Text(unknown==0?saleMoney(total-cost):'Indisponível')),
          ListTile(title:const Text('Resultado após despesas registradas'),trailing:Text(unknown==0?saleMoney(total-cost-expenses):'Indisponível')),
          if(unknown>0)Padding(padding:const EdgeInsets.all(12),child:Text('$unknown itens vendidos sem custo histórico. Não é possível calcular o lucro completo.')),
          const Padding(padding:EdgeInsets.all(12),child:Text('Resultado parcial: não inclui despesas, impostos ou taxas que não tenham sido registrados. Vendas a prazo são contabilizadas na data da venda.')),
        ])),
        Wrap(spacing:8,children:[
          for(final period in ['Hoje','Mês','Ano'])ActionChip(label:Text(period),onPressed:()async{
            final now=DateTime.now();
            setState(()=>range=DateTimeRange(start:period=='Hoje'?DateTime(now.year,now.month,now.day):period=='Mês'?DateTime(now.year,now.month):DateTime(now.year),end:now));
            await load();
          }),
        ]),
        Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Evolução do faturamento',style:Theme.of(context).textTheme.titleMedium),
          if(daily.isEmpty)const Text('Sem vendas no período'),
          for(final entry in daily.entries)Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[Expanded(child:Text(entry.key.split('-').reversed.join('/'))),Text(saleMoney(entry.value))]),
            const SizedBox(height:4),
            LinearProgressIndicator(value:entry.value/peak,minHeight:12,borderRadius:BorderRadius.circular(4)),
          ])),
        ]))),
        const Text('Produtos mais vendidos (unidades)'),
        ...items.map((i)=>ListTile(title:Text(i['name'].toString()),subtitle:LinearProgressIndicator(value:(i['quantity'] as num)/(items.first['quantity'] as num)),trailing:Text('${i['quantity']}'))),
        const Divider(),const Text('Formas de pagamento na venda'),
        ...payments.map((p)=>Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Row(children:[Expanded(child:Text(p['method'].toString())),Text(saleMoney(p['amount'] as int))]),const SizedBox(height:6),LinearProgressIndicator(minHeight:16,borderRadius:BorderRadius.circular(4),value:(payments.first['amount'] as int)>0?(p['amount'] as int)/(payments.first['amount'] as int):0.0)]))),
      ],
    ]));
  }
}
