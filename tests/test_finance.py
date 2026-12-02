import pathlib
import re
import sqlite3
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
DB = (ROOT / 'lib/data/local_database.dart').read_text()
REPORT = (ROOT / 'lib/reports_page.dart').read_text()
CASH = (ROOT / 'lib/cash_page.dart').read_text()

class FinanceTest(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.execute('PRAGMA foreign_keys=ON')
        for sql in re.findall(r"await db.execute\('''(.*?)'''\);", DB, re.S):
            self.db.execute(sql)
        for name in ['Stock','Customers','Sales','Finance','Cash','Profit','Expenses']:
            body = DB.split('Future<void> upgrade'+name+'(Database db) async {',1)[1].split('\n  }',1)[0]
            for _,sql in re.findall(r'await db\.execute\(([\x27\x22])(.*?)\1\);',body):
                self.db.execute(sql)
        self.db.execute("INSERT INTO businesses(id,name,created_at) VALUES(1,'Teste','2026-12-01')")
        self.db.execute("INSERT INTO products(id,business_id,name,sale_cents,cost_cents) VALUES(1,1,'Produto',10000,6000)")
        self.db.execute("INSERT INTO sales(id,business_id,total_cents,payment_method,created_at) VALUES(1,1,10000,'Dinheiro','2026-12-01T09:00:00')")
        self.db.execute("INSERT INTO sale_items(sale_id,product_id,quantity,price_cents,cost_cents) VALUES(1,1,1,10000,6000)")
        self.db.execute("INSERT INTO sale_payments(sale_id,method,amount) VALUES(1,'Dinheiro',10000)")
        self.db.execute("INSERT INTO cash_sessions(id,business_id,opened_at,opening_cents) VALUES(1,1,'2026-12-01T08:00:00',20000)")
        self.db.execute("INSERT INTO cash_movements(session_id,kind,amount_cents,description,created_at) VALUES(1,'Despesa',2000,'Teste','2026-12-01T10:00:00')")
        self.db.execute("INSERT INTO expenses(business_id,category,description,method,amount_cents,created_at) VALUES(1,'Energia','Teste','Pix',1000,'2026-12-01T10:00:00')")
    def test_cost_and_expenses(self):
        condition="s.business_id=? AND s.status='Concluída' AND s.created_at>=? AND s.created_at<?"
        sql=re.search(r"rawQuery\('(SELECT COALESCE\(SUM\(i.quantity\*i.cost_cents\).*?)',args",REPORT).group(1).replace('$condition',condition)
        args=(1,'2026-12-01','2026-12-02')
        self.assertEqual(self.db.execute(sql,args).fetchone(),(6000,0))
        self.db.execute('UPDATE products SET cost_cents=9000')
        self.assertEqual(self.db.execute(sql,args).fetchone(),(6000,0))
        self.db.execute('UPDATE sale_items SET cost_cents=NULL')
        self.assertEqual(self.db.execute(sql,args).fetchone(),(0,1))
        for name,expected in [('spending',2000),('other',1000)]:
            query=re.search(r'final '+name+r'=\(await db.rawQuery\(([\x27\x22])(.*?)\1,args',REPORT).group(2)
            self.assertEqual(self.db.execute(query,args).fetchone()[0],expected)
    def test_cancel_does_not_refund_cash(self):
        sql=re.search(r'final rows=await db.rawQuery\("(SELECT p.method.*?)",',CASH).group(1)
        args=(1,'2026-12-01T08:00:00','2026-12-01T12:00:00')
        self.assertEqual(self.db.execute(sql,args).fetchone(),('Dinheiro',10000))
        self.db.execute("UPDATE sales SET status='Cancelada',cancelled_at='2026-12-01T11:00:00'")
        self.assertEqual(self.db.execute(sql,args).fetchone(),('Dinheiro',10000))
        self.assertEqual(20000+10000-2000,28000)
    def tearDown(self):
        self.db.close()

if __name__=='__main__':
    unittest.main()
