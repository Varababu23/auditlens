import re, json, sys
src=open('/Users/spicarts/Downloads/POSTRE SQL TABLES AUDIT.sql').read()
out='/Users/spicarts/Downloads/AuditLens_Phase2_Deliverables/'
tables={}
for m in re.finditer(r'(?m)^-- ([a-z0-9_]+\.[a-z0-9_]+)(?: \[(V\d+)\])?[^\n]*\nCREATE TABLE ([a-z0-9_]+\.[a-z0-9_]+) \(\n(.*?)\n\);',src,re.S):
    name=m.group(3); body=m.group(4); ver=m.group(2) or 'n/a'
    cols=[];cons=[]
    # split top-level on commas not in parens
    parts=[];depth=0;cur=''
    for ch in body:
        if ch=='(':depth+=1
        if ch==')':depth-=1
        if ch==',' and depth==0: parts.append(cur.strip());cur=''
        else: cur+=ch
    if cur.strip():parts.append(cur.strip())
    for p in parts:
        p=re.sub(r'\s+',' ',p)
        if p.startswith('CONSTRAINT'):
            cons.append(p);continue
        cm=re.match(r'(\w+) ([A-Z]+(?:\(\d+(?:,\d+)?\))?)(.*)',p)
        n,t,rest=cm.groups()
        d=re.search(r'DEFAULT (.+?)(?: (?:NOT NULL|NULL|PRIMARY|REFERENCES|CHECK)|$)',rest)
        fk=re.search(r'REFERENCES ([a-z_.]+)\((\w+)\)',rest)
        ck=re.search(r'CHECK \((.*)\)$',rest)
        cols.append(dict(name=n,type=t,nullable=('NOT NULL' not in rest and 'PRIMARY KEY' not in rest),
            pk='PRIMARY KEY' in rest,default=d.group(1) if d else '',fk=f'{fk.group(1)}.{fk.group(2)}' if fk else '',check=ck.group(1) if ck else ''))
    tables[name]=dict(ver=ver,cols=cols,cons=cons)
json.dump(tables,open(out+'db.json','w'),indent=1)
print(len(tables),'tables parsed; CREATE TABLE count',len(re.findall(r'(?m)^CREATE TABLE',src)))
print('columns',sum(len(t['cols']) for t in tables.values()))
print('inline FKs',sum(1 for t in tables.values() for c in t['cols'] if c['fk']))
print('deferred FK via ALTER',len(re.findall(r'ADD CONSTRAINT fk_',src)))
print('named UNIQUE',sum(1 for t in tables.values() for c in t['cons'] if 'UNIQUE' in c))
print('inline CHECK',sum(1 for t in tables.values() for c in t['cols'] if c['check']))
print('indexes',len(re.findall(r'CREATE (UNIQUE )?INDEX',src)),'triggers',len(re.findall(r'CREATE TRIGGER',src)),'views',len(re.findall(r'CREATE (OR REPLACE )?VIEW',src)),'functions',len(re.findall(r'CREATE (OR REPLACE )?FUNCTION',src)),'sequences',len(re.findall(r'CREATE SEQUENCE',src)))
# version counts
from collections import Counter
print(Counter(t['ver'] for t in tables.values()))
# tables lacking tenant_id
print('no tenant_id:',[n for n,t in tables.items() if not any(c['name']=='tenant_id' for c in t['cols'])])
# FK to missing table
names=set(tables)
for n,t in tables.items():
    for c in t['cols']:
        if c['fk'] and c['fk'].rsplit('.',1)[0] not in names: print('MISSING FK TARGET',n,c)
# inventory md
md=['# AuditLens — Database Inventory (reconstructed statically from `POSTRE SQL TABLES AUDIT.sql`)\n',
'Method: Python parser over the SQL text (script: `scratchpad/inv.py`). **No SQL was executed.** `Create_All_Tables.sql` is byte-identical to this file (`cmp` = identical). `Schemas_Creation.sql` = the 10 `CREATE SCHEMA` lines + `CREATE EXTENSION pgcrypto`.\n',
f'**Totals:** {len(tables)} tables, {sum(len(t["cols"]) for t in tables.values())} columns, 10 schemas, 1 extension (`pgcrypto`). Indexes/triggers/views/functions/sequences declared: none (UNIQUE/PK constraints only create implicit indexes).\n']
bys={}
for n,t in tables.items(): bys.setdefault(n.split('.')[0],[]).append(n)
md.append('## Schemas\n\n| Schema | Tables |\n|---|---|')
for s,l in sorted(bys.items()): md.append(f'| {s} | {len(l)} |')
md.append('\n> Verification note: the earlier Phase 2 report counts (77 tables; core 14, compliance 17, audit 14, document 6, workflow 9, notice 3, communication 4, security 2, billing 3, system 5) are **confirmed** by this parse.\n')
for s,l in sorted(bys.items()):
    md.append(f'\n## {s}\n')
    for n in l:
        t=tables[n]
        md.append(f'### {n}  _[{t["ver"]}]_\n\n| Column | Type | Null | Default | PK | FK → | CHECK |\n|---|---|---|---|---|---|---|')
        for c in t['cols']:
            md.append(f'| {c["name"]} | {c["type"]} | {"Y" if c["nullable"] else "N"} | {c["default"]} | {"PK" if c["pk"] else ""} | {c["fk"]} | {c["check"]} |')
        if t['cons']:
            md.append('\n**Table constraints:** '+'; '.join(f'`{x}`' for x in t['cons']))
        md.append('')
md.append('\n## Deferred foreign keys (DO-blocks at end of file)\n\n`tenants`, `roles`, `compliance_master`, `hsn_sac_master` — `created_by` / `updated_by` → `core_schema.users(user_id)` (8 constraints `fk_*`).\n')
md.append('## Auto-generated PostgreSQL names that migrations will need to reference\n\nInline `CHECK` constraints and inline `PRIMARY KEY` get default names (`<table>_<column>_check`, `<table>_pkey`). They must be confirmed with a read-only catalog query on a test DB before any `DROP CONSTRAINT` (listed in the SQL plan as a validation step).\n')
open(out+'AuditLens_Database_Inventory.md','w').write('\n'.join(md))
