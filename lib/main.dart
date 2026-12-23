import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

const brand = Color(0xFF087F68);
final money = NumberFormat('#,##0.##');
final dateFmt = DateFormat('yyyy-MM-dd HH:mm');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  await PosDb.instance.open();
  runApp(const SmartMoneyApp());
}

class SmartMoneyApp extends StatelessWidget {
  const SmartMoneyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Smart Money POS', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: brand), useMaterial3: true,
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder())),
    home: const DashboardPage());
}

class PosDb {
  PosDb._();
  static final instance = PosDb._();
  Database? _db;
  Database get db => _db!;
  Future<void> open() async {
    if (_db != null) return;
    final dir = await getApplicationDocumentsDirectory();
    _db = await openDatabase(p.join(dir.path, 'smart_money_pos_v4.db'),
      version: 1, onCreate: (d, _) async {
        await d.execute('''CREATE TABLE wallets(
          id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE,
          opening_balance REAL NOT NULL DEFAULT 0, active INTEGER NOT NULL DEFAULT 1)''');
        await d.execute('''CREATE TABLE transactions(
          id TEXT PRIMARY KEY, kind TEXT NOT NULL, amount REAL NOT NULL,
          fee REAL NOT NULL DEFAULT 0, from_wallet TEXT, to_wallet TEXT,
          description TEXT, reference TEXT, counterparty TEXT,
          occurred_at TEXT NOT NULL, created_at TEXT NOT NULL,
          synced INTEGER NOT NULL DEFAULT 0, voided INTEGER NOT NULL DEFAULT 0)''');
        await d.execute('''CREATE TABLE ledger_entries(
          id TEXT PRIMARY KEY, transaction_id TEXT NOT NULL,
          wallet_id TEXT NOT NULL, amount REAL NOT NULL,
          FOREIGN KEY(transaction_id) REFERENCES transactions(id),
          FOREIGN KEY(wallet_id) REFERENCES wallets(id))''');
        await d.execute('CREATE INDEX idx_tx_date ON transactions(occurred_at DESC)');
        await d.execute('CREATE INDEX idx_entries_wallet ON ledger_entries(wallet_id)');
        for (final name in ['KBZPay','WavePay','AYA Pay','Cash']) {
          await d.insert('wallets', {'id': const Uuid().v4(), 'name': name, 'opening_balance': 0.0, 'active': 1});
        }
      });
    await db.execute('PRAGMA foreign_keys = ON');
  }
  Future<List<Map<String,Object?>>> wallets() => db.query('wallets', where:'active=1', orderBy:'name');
  Future<List<Map<String,Object?>>> transactions({int limit=100}) => db.rawQuery('''
    SELECT t.*, f.name AS from_name, w.name AS to_name FROM transactions t
    LEFT JOIN wallets f ON f.id=t.from_wallet LEFT JOIN wallets w ON w.id=t.to_wallet
    ORDER BY t.occurred_at DESC LIMIT ?''',[limit]);
  Future<Map<String,double>> balances() async {
    final result=<String,double>{};
    for(final w in await wallets()) {
      final rows=await db.rawQuery('''SELECT COALESCE(SUM(e.amount),0) total
        FROM ledger_entries e JOIN transactions t ON t.id=e.transaction_id
        WHERE e.wallet_id=? AND t.voided=0''',[w['id']]);
      result[w['id'] as String]=(w['opening_balance'] as num).toDouble()+((rows.first['total'] as num).toDouble());
    }
    return result;
  }
  Future<void> addTransaction({required String kind, required double amount, required double fee,
    String? fromWallet, String? toWallet, String? description, String? reference, String? counterparty}) async {
    if(amount<=0 || fee<0) throw Exception('Amount must be positive and fee cannot be negative.');
    if(['cash_in','cash_out','transfer'].contains(kind) &&
      (fromWallet==null || toWallet==null || fromWallet==toWallet)) throw Exception('Choose two different wallets.');
    if(kind=='expense' && fromWallet==null) throw Exception('Select expense wallet.');
    if(kind=='debt_given' && fromWallet==null) throw Exception('Select lending wallet.');
    if(['fee_income','debt_collected'].contains(kind) && toWallet==null) throw Exception('Select receiving wallet.');
    final id=const Uuid().v4(), now=DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.insert('transactions', {'id':id,'kind':kind,'amount':amount,'fee':fee,
        'from_wallet':fromWallet,'to_wallet':toWallet,'description':description,'reference':reference,
        'counterparty':counterparty,'occurred_at':now,'created_at':now,'synced':0,'voided':0});
      Future<void> entry(String wallet,double value) async => txn.insert('ledger_entries',
        {'id':const Uuid().v4(),'transaction_id':id,'wallet_id':wallet,'amount':value});
      if(['cash_in','cash_out','transfer'].contains(kind)) {
        await entry(fromWallet!,-amount); await entry(toWallet!,amount);
      } else if(kind=='fee_income' || kind=='debt_collected') {
        await entry(toWallet!,amount);
      } else if(kind=='expense' || kind=='debt_given') {
        await entry(fromWallet!,-amount);
      }
      if(fee>0 && toWallet!=null && kind!='fee_income') await entry(toWallet,fee);
    });
  }
  Future<void> voidTransaction(String id,String reason) async {
    if(reason.trim().length<3) throw Exception('Enter a reason (at least 3 characters).');
    await db.update(
  'transactions',
  {'voided': 1, 'description': reason},
  where: 'id=? AND voided=0',
  whereArgs: [id],
);
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override State<DashboardPage> createState()=>_DashboardPageState();
}
class _DashboardPageState extends State<DashboardPage> {
  List<Map<String,Object?>> wallets=[],txs=[];
  Map<String,double> balances={}; bool loading=true;
  @override void initState(){super.initState();refresh();}
  Future<void> refresh() async {
    setState(()=>loading=true);
    wallets=await PosDb.instance.wallets(); txs=await PosDb.instance.transactions();
    balances=await PosDb.instance.balances();
    if(mounted)setState(()=>loading=false);
  }
  String walletName(String? id) {
    for(final w in wallets){if(w['id']==id)return w['name'] as String;}
    return '—';
  }
  Future<void> add() async {
    final ok=await showDialog<bool>(context:context,builder:(_)=>NewTransactionDialog(wallets:wallets));
    if(ok==true)refresh();
  }
  @override Widget build(BuildContext context) {
    final total=balances.values.fold<double>(0,(a,b)=>a+b);
    return Scaffold(appBar:AppBar(title:const Text('Smart Money POS'),actions:[
      IconButton(onPressed:refresh,icon:const Icon(Icons.refresh))]),
      floatingActionButton:FloatingActionButton.extended(onPressed:add,icon:const Icon(Icons.add),label:const Text('New transaction')),
      body:loading?const Center(child:CircularProgressIndicator()):
      Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1000),
        child:ListView(padding:const EdgeInsets.all(16),children:[
          Card(color:brand,child:Padding(padding:const EdgeInsets.all(20),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('Total wallet balance',style:TextStyle(color:Colors.white70)),
              const SizedBox(height:8),Text('${money.format(total)} Ks',
                style:const TextStyle(color:Colors.white,fontSize:30,fontWeight:FontWeight.bold)),
              const Text('Offline-first • Saved on this device',style:TextStyle(color:Colors.white70))]))),
          const Padding(padding:EdgeInsets.symmetric(vertical:10),child:Text('Wallets',
            style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))),
          GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
            crossAxisCount:MediaQuery.sizeOf(context).width>650?4:2,childAspectRatio:1.65,
            crossAxisSpacing:10,mainAxisSpacing:10,children:wallets.map((w)=>Card(child:Padding(
              padding:const EdgeInsets.all(12),child:Column(mainAxisAlignment:MainAxisAlignment.center,
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(w['name'] as String,style:const TextStyle(fontWeight:FontWeight.w600)),
                const SizedBox(height:8),Text('${money.format(balances[w['id']]??0)} Ks',
                  style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold))])))).toList()),
          const Padding(padding:EdgeInsets.only(top:18,bottom:8),child:Text('Recent transactions',
            style:TextStyle(fontSize:20,fontWeight:FontWeight.bold))),
          if(txs.isEmpty) const Card(child:Padding(padding:EdgeInsets.all(18),
            child:Text('မှတ်တမ်းမရှိသေးပါ။ New transaction ကိုနှိပ်ပြီး စတင်ပါ။'))),
          ...txs.map((t)=>Card(child:ListTile(
            leading:CircleAvatar(child:Icon(t['voided']==1?Icons.block:Icons.receipt_long)),
            title:Text('${kindLabel(t['kind'] as String)} • ${money.format(t['amount'])} Ks'),
            subtitle:Text('${walletName(t['from_wallet'] as String?)} → ${walletName(t['to_wallet'] as String?)}\\n${t['reference']??''}  ${dateFmt.format(DateTime.parse(t['occurred_at'] as String).toLocal())}'),
            isThreeLine:true,
            trailing:t['voided']==1?const Chip(label:Text('VOID')):PopupMenuButton<String>(
              onSelected:(v)async{
                final c=TextEditingController();
                final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
                  title:const Text('Void transaction'),content:TextField(controller:c,decoration:const InputDecoration(labelText:'Reason')),
                  actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
                    FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm'))]));
                if(ok==true){await PosDb.instance.voidTransaction(t['id'] as String,c.text);refresh();}
              },itemBuilder:(_)=>const [PopupMenuItem(value:'void',child:Text('Void transaction'))]),
          ))),
          const SizedBox(height:90),
        ]))));
  }
}
String kindLabel(String k)=>switch(k){
  'cash_in'=>'Cash In','cash_out'=>'Cash Out','transfer'=>'Transfer','fee_income'=>'Fee Income',
  'expense'=>'Expense','debt_given'=>'Debt Given','debt_collected'=>'Debt Collected',_=>k};

class NewTransactionDialog extends StatefulWidget {
  final List<Map<String,Object?>> wallets;
  const NewTransactionDialog({super.key,required this.wallets});
  @override State<NewTransactionDialog> createState()=>_NewTransactionDialogState();
}
class _NewTransactionDialogState extends State<NewTransactionDialog>{
  String kind='cash_in'; String? from,to;
  final amount=TextEditingController(),fee=TextEditingController(text:'0'),
    desc=TextEditingController(),ref=TextEditingController(),person=TextEditingController();
  bool saving=false;
  @override void initState(){super.initState();
    if(widget.wallets.isNotEmpty){from=widget.wallets.first['id'] as String;
      to=(widget.wallets.length>1?widget.wallets[1]:widget.wallets.first)['id'] as String;}
  }
  bool get needsFrom=>['cash_in','cash_out','transfer','expense','debt_given'].contains(kind);
  bool get needsTo=>['cash_in','cash_out','transfer','fee_income','debt_collected'].contains(kind);
  Future<void> save() async {
    final a=double.tryParse(amount.text.replaceAll(',',''));
    final f=double.tryParse(fee.text.replaceAll(',',''))??0;
    if(a==null||a<=0){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('မှန်ကန်သော Amount ထည့်ပါ')));return;}
    setState(()=>saving=true);
    try{
      await PosDb.instance.addTransaction(kind:kind,amount:a,fee:f,
        fromWallet:needsFrom?from:null,toWallet:needsTo?to:null,
        description:desc.text,reference:ref.text,counterparty:person.text);
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}
    finally{if(mounted)setState(()=>saving=false);}
  }
  Widget walletSelect(String label,String? value,ValueChanged<String?> change)=>DropdownButtonFormField<String>(
    value:value,decoration:InputDecoration(labelText:label),
    items:widget.wallets.map((w)=>DropdownMenuItem(value:w['id'] as String,child:Text(w['name'] as String))).toList(),
    onChanged:change);
  @override Widget build(BuildContext context)=>AlertDialog(title:const Text('New transaction'),
    content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(value:kind,decoration:const InputDecoration(labelText:'Transaction type'),
        items:const [
          DropdownMenuItem(value:'cash_in',child:Text('Cash In (e-money to customer)')),
          DropdownMenuItem(value:'cash_out',child:Text('Cash Out (cash to customer)')),
          DropdownMenuItem(value:'transfer',child:Text('Wallet Transfer')),
          DropdownMenuItem(value:'fee_income',child:Text('Fee Income')),
          DropdownMenuItem(value:'expense',child:Text('Business Expense')),
          DropdownMenuItem(value:'debt_given',child:Text('Debt Given')),
          DropdownMenuItem(value:'debt_collected',child:Text('Debt Collected')),
        ],onChanged:(v)=>setState(()=>kind=v!)),
      const SizedBox(height:10),
      if(needsFrom)walletSelect(kind=='expense'||kind=='debt_given'?'Wallet paid from':'Source wallet',from,(v)=>setState(()=>from=v)),
      if(needsTo)Padding(padding:const EdgeInsets.only(top:10),
        child:walletSelect(kind=='fee_income'||kind=='debt_collected'?'Wallet received to':'Destination wallet',to,(v)=>setState(()=>to=v))),
      const SizedBox(height:10),
      TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:const InputDecoration(labelText:'Amount (MMK)')),
      if(['cash_in','cash_out','transfer'].contains(kind))...[
        const SizedBox(height:10),TextField(controller:fee,keyboardType:const TextInputType.numberWithOptions(decimal:true),
          decoration:const InputDecoration(labelText:'Service fee (MMK)'))],
      const SizedBox(height:10),TextField(controller:person,decoration:const InputDecoration(labelText:'Customer / counterparty')),
      const SizedBox(height:10),TextField(controller:ref,decoration:const InputDecoration(labelText:'Reference / receipt no.')),
      const SizedBox(height:10),TextField(controller:desc,decoration:const InputDecoration(labelText:'Note')),
    ]))),
    actions:[TextButton(onPressed:saving?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),
      FilledButton(onPressed:saving?null:save,child:saving?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Text('Save'))]);
}
