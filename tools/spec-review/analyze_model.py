import json,collections,re,csv,subprocess,sys
M=json.load(open(sys.argv[1] if len(sys.argv)>1 else 'spec/original/model.json'))
kw=set(subprocess.run(['psql','-Atc',"select word from pg_get_keywords() where catcode in ('R','T')"],capture_output=True,text=True).stdout.split())
F=collections.defaultdict(list)
inscope={m['m'] for m in M}
for m in M:
  for t in m['tables']:
    tn=f"{m['sch']}.{t['n']}"; cols=t['cols']; names=[c['n'] for c in cols]
    # 1 note smearing
    notes=collections.Counter(c['note'] for c in cols if c['note'] not in('—','','Surrogate key'))
    if any(v>=3 for v in notes.values()): F['notes_smeared'].append(tn)
    # 2 enum copied to wrong column
    en=collections.defaultdict(list)
    for c in cols:
      if c['enum']: en[tuple(c['enum'])].append(c['n'])
    for e,cs in en.items():
      if len(cs)>1 and not all(x in('from_format','to_format') for x in cs):
        F['enum_copied'].append(f"{tn}: {', '.join(cs)} → {'|'.join(e[:4])}…")
    for c in cols:
      n,pg=c['n'],c['pg']
      if c['enum'] and set(c['enum'])&{'UN','LOCODE','units'}: F['enum_bad_parse'].append(f"{tn}.{n}")
      # 3 types
      if (n.endswith('_at') or n in('at','from','to')) and 'timestamptz' not in pg and pg not in('date',):
        F['type_time'].append(f"{tn}.{n} {pg}")
      if (n.endswith('_on') or n in('valid_from','valid_to')) and pg not in('date','timestamptz'):
        F['type_date'].append(f"{tn}.{n} {pg}")
      if n in('action','channel','connector_code','service_type','kind') and pg=='uuid':
        F['type_uuid_wrong'].append(f"{tn}.{n} uuid")
      if n=='job_id' and pg!='uuid': F['type_jobid'].append(f"{tn}.{n} {pg}")
      if n in('branch_id',) and pg!='uuid': F['type_uuid_wrong'].append(f"{tn}.{n} {pg}")
      if n in kw: F['reserved'].append(f"{tn}.{n}")
      # 7 not null on optional-looking
      opt=re.search(r'(released_at|resolved_at|approved_by|approved_at|valid_to|effective_to|reason|_ref$|rejection|error$|done_at|filed_on|sent_at|issued_at|cleared_at|responded_at|revoked_at|notified_at|stopped_at|last_used_at|circuit_open_until|delivery_proof|expiry_date|checked_at|confirmed_by|confirmed_at|accepted_at|on_behalf_of|resolution|root_cause|loss_reason)',n)
      if opt and c['nn']: F['notnull_optional'].append(f"{tn}.{n}")
    # 4 pk on non-own key
    pk=t['pk']
    own=t['n'].rstrip('s')
    if pk in('customer_id','supplier_id','company_id','seller_id','bank_account_id','grantor_id','import_entry_id') :
      F['pk_wrong'].append(f"{tn} PK={pk}")
    # status without enum
    for c in cols:
      if c['n'] in('status','stage','decision','result','outcome') and not c['enum']:
        F['status_no_check'].append(f"{tn}.{c['n']}")
    # uniq
    if len(t['uniq'])>2: F['uniq_wrong'].append(f"{tn}: {len(t['uniq'])} cols → note says: {cols[0]['note']}")
    # money without currency
    money=[c['n'] for c in cols if c['pg'].startswith('numeric') and re.search(r'amount|amt|total|price|cost|revenue|limit|value|net|gross|vat|wht|zakat|fee|collected|owed|budget|actual|estimate|exposure',c['n']) and not re.search(r'pct|rate$|_kg|qty|_sar$',c['n'])]
    if money and not any(re.search(r'currency',x) for x in names): F['money_no_currency'].append(f"{tn}: {', '.join(money[:5])}")
    for c in cols:
      if c['n'].endswith('_sar'): F['sar_hardcoded'].append(f"{tn}.{c['n']}")
    for x in t['xrefs']:
      if x['m'] not in inscope and x['m']!='core': F['xref_out_of_scope'].append(f"{tn}.{x['c']}→{x['m']}")
    for fk in t['fks']:
      tgt=fk['to']
      tt=[tt for mm in M for tt in mm['tables'] if f"{mm['sch']}.{tt['n']}"==tgt][0]
      if tt['pk']!=fk['c']: F['fk_wrong_target'].append(f"{tn}.{fk['c']} → {tgt} (PK={tt['pk']})")
      elif tt['pk'] in('customer_id','company_id','supplier_id'): F['fk_wrong_target'].append(f"{tn}.{fk['c']} → {tgt} (PK={tt['pk']}, ليس جدول العملاء)")
print(json.dumps({k:sorted(set(v)) for k,v in F.items()},ensure_ascii=False,indent=1))
print({k:len(set(v)) for k,v in F.items()},file=sys.stderr)
print('tables',sum(len(m['tables']) for m in M),file=sys.stderr)
