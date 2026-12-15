import json,re,sys
d=json.load(open('db_parsed.json'))
T={t:{c['name'] for c in v['cols']} for t,v in d.items()}
pk={t:[c['name'] for c in v['cols'] if c['pk']] for t,v in d.items()}
D='deliverables/'
fwd=open(D+'AuditLens_Migration_Forward.sql').read()
idx=open(D+'AuditLens_Migration_Forward_M012_indexes.sql').read()
rb=open(D+'AuditLens_Migration_Rollback.sql').read()
# new tables + columns from CREATE TABLE in forward
new={}
for m in re.finditer(r'CREATE TABLE (\w+\.\w+) \((.*?)\n\);',fwd,re.S):
    cols=set()
    for line in m.group(2).split('\n'):
        mm=re.match(r'\s*(\w+)\s+(UUID|VARCHAR|TEXT|BOOLEAN|INTEGER|SMALLINT|NUMERIC|DATE|TIME|TIMESTAMPTZ|JSONB|CHAR)',line)
        if mm: cols.add(mm.group(1))
        # multi-col lines
        for mm in re.finditer(r'(?:,|^)\s*(\w+)\s+(?:NUMERIC|UUID)\b',line): cols.add(mm.group(1))
    new[m.group(1)]=cols
# added columns
added={}
for m in re.finditer(r'ALTER TABLE (\w+\.\w+)\s+((?:ADD COLUMN[^;]*?));',fwd,re.S):
    for c in re.findall(r'ADD COLUMN IF NOT EXISTS (\w+)',m.group(2)): added.setdefault(m.group(1),set()).add(c)
for t,c in added.items(): added[t]=c
err=[]
def cols(t): return (T.get(t,set())|new.get(t,set())|added.get(t,set())) if (t in T or t in new) else None
# 1. every schema.table mentioned exists
for name,txt in (('fwd',fwd),('idx',idx),('rb',rb)):
    for t in set(re.findall(r'\b((?:core|compliance|workflow|document|audit|notice|communication|billing|security|system)_schema\.\w+)',txt)):
        if t not in T and t not in new and not t.split('.')[1].startswith(('uq_','ix_','fk_','ck_')): err.append(f'{name}: unknown table/object {t}')
# 2. REFERENCES targets
for m in re.finditer(r'REFERENCES (\w+\.\w+)\((\w+)\)',fwd):
    t,c=m.groups()
    cs=cols(t)
    if cs is None or c not in cs: err.append(f'FK target missing {t}.{c}')
# 3. index columns
for name,txt in (('fwd',fwd),('idx',idx)):
    for m in re.finditer(r'CREATE (?:UNIQUE )?INDEX (?:CONCURRENTLY )?(?:IF NOT EXISTS )?\w+\s+ON (\w+\.\w+)\s*\(([^;]*?)\)\s*(?:WHERE ([^;]*))?;',txt):
        t,cl,w=m.groups(); cs=cols(t)
        if cs is None: err.append(f'{name}: idx table {t}'); continue
        for tok in re.findall(r'\b([a-z_0-9]+)\b',re.sub(r"'[^']*'|::\w+|COALESCE|DESC|\d+",'',cl+' '+(w or ''))):
            if tok in('is','null','not','and','false','true','removed_at') and tok!='removed_at': continue
            if tok in ('is','null','not','and','false','true'): continue
            if tok not in cs: err.append(f'{name}: index on {t}: column {tok} not found')
# 4. UPDATE/ALTER column refs
for m in re.finditer(r'ALTER TABLE (\w+\.\w+) ALTER COLUMN (\w+)',fwd+rb):
    t,c=m.groups(); cs=cols(t)
    if cs is None or c not in cs: err.append(f'ALTER COLUMN {t}.{c} missing')
for m in re.finditer(r'ALTER TABLE (\w+\.\w+) (?:DROP COLUMN IF EXISTS (\w+)(?:, DROP COLUMN IF EXISTS (\w+))*)',rb): pass
print('new tables',len(new)); print('\n'.join(err) or 'NO STATIC ERRORS'); 
# composite FK tables must have tenant_id and organization_id
for m in re.finditer(r'ALTER TABLE (\w+\.\w+) ADD CONSTRAINT fk_\w+_org_tenant',fwd):
    t=m.group(1); cs=cols(t)
    if not({'tenant_id','organization_id'}<=cs): print('COMPOSITE FK col missing',t,{'tenant_id','organization_id'}-cs)
