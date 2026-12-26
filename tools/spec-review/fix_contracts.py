#!/usr/bin/env python3
"""Build spec/fixed/openapi.json and spec/fixed/asyncapi.json from the originals.

Applies the contract findings in docs/FRD-REVIEW.md (FX-16 … FX-20) and keeps the API
in step with the column changes in db/migrations/0002 and 0003.

    python3 tools/spec-review/fix_contracts.py
"""
import copy
import csv
import importlib.util
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
# Read RENAMES without running the generator's printing: parse the literal from source.
src = (ROOT / "tools/spec-review/build_fixes.py").read_text()
RENAMES = eval(src[src.index("RENAMES = {") + len("RENAMES = "): src.index("}\n", src.index("RENAMES = {")) + 1])

o = json.loads((ROOT / "spec/original/openapi.json").read_text())
a = json.loads((ROOT / "spec/original/asyncapi.json").read_text())
S = o["components"]["schemas"]

NEW_PK = {  # schema -> (old path param, new pk)
    "M06_drawback_claims": ("import_entry_id", "drawback_claim_id"), "M06_hs_rulings": ("customer_id", "hs_ruling_id"),
    "M07_agent_authorisations": ("grantor_id", "authorisation_id"), "M07_customer_documents": ("customer_id", "customer_document_id"),
    "M19_ap_invoices": ("supplier_id", "ap_invoice_id"), "M19_ar_items": ("customer_id", "ar_item_id"),
    "M19_bank_recs": ("bank_account_id", "bank_rec_id"), "M19_cod_liabilities": ("seller_id", "cod_liability_id"),
    "M19_gl_periods": ("company_id", "period_id"), "M20_billing_schedules": ("customer_id", "billing_schedule_id"),
    "M24_surcharge_exemptions": ("customer_id", "surcharge_exemption_id"),
}
CURRENCY_ADDED = ["M03_rf_job_trips", "M06_customs_bonds", "M06_customs_entries", "M06_drawback_claims", "M06_duty_payments",
                  "M06_penalties", "M19_ap_batches", "M19_ap_invoices", "M19_ar_items", "M19_ar_receipts", "M19_cod_liabilities",
                  "M20_disputes", "M20_proformas", "M20_service_credits", "M22_collection_contacts", "M22_credit_securities",
                  "M22_write_offs", "M23_opportunities", "M24_surcharges", "M25_maverick_spend", "M25_supplier_credit_notes",
                  "M25_supplier_invoices", "M25_supplier_quotes", "M27_cp_payments"]
SERVER_OWNED = {"tenant_id", "created_by", "created_at", "updated_at", "row_version", "status",
                "job_no", "entry_number", "invoice_number", "quotation_no", "po_number", "journal_number", "do_number", "query_no"}


def schema_table(name: str) -> str:
    mod, tbl = name.split("_", 1)
    return f"{mod.lower()}.{tbl}"


# ---------------- FX-20 merged schemas: header and line tables were flattened into one object ----------------
MODEL = json.loads((ROOT / "spec/original/model.json").read_text())
TABLES = {f"{m['m']}_{t['n']}": t for m in MODEL for t in m["tables"]}
PG2JSON = [("uuid[]", {"type": "array", "items": {"type": "string", "format": "uuid"}}), ("uuid", {"type": "string", "format": "uuid"}),
           ("timestamptz", {"type": "string", "format": "date-time"}), ("date", {"type": "string", "format": "date"}),
           ("boolean", {"type": "boolean"}), ("integer", {"type": "integer"}), ("numeric", {"type": "string", "format": "decimal"}),
           ("jsonb", {"type": "object"}), ("text[]", {"type": "array", "items": {"type": "string"}}), ("", {"type": "string"})]
def col_schema(c):
    for k, v in PG2JSON:
        if c["pg"].startswith(k):
            v = dict(v)
            m = re.match(r"varchar\((\d+)\)", c["pg"])
            if m: v["maxLength"] = int(m.group(1))
            if c["enum"]: v["enum"] = c["enum"]
            return v
MERGED = []
for name in list(S):
    t = TABLES.get(name)
    if not t:
        continue
    own = [c["n"] for c in t["cols"]]
    extra = [k for k in S[name].get("properties", {}) if k not in own]
    if not extra:
        S[name]["required"] = list(dict.fromkeys(S[name].get("required", [])))
        continue
    mod = name.split("_", 1)[0]
    for child_name, child in TABLES.items():
        if not child_name.startswith(mod + "_") or child_name == name or child_name in S:
            continue
        fk_parent = any(fk["to"].endswith("." + t["n"]) for fk in child["fks"])
        if not fk_parent:
            continue
        S[child_name] = {"type": "object", "description": child["d"], "properties": {c["n"]: col_schema(c) for c in child["cols"]},
                         "required": [c["n"] for c in child["cols"] if c["nn"]]}
        S[name]["properties"][child["n"]] = {"type": "array", "items": {"$ref": f"#/components/schemas/{child_name}"}}
        MERGED.append(f"{name} -> {child_name}")
    for k in extra:
        S[name]["properties"].pop(k, None)
    S[name]["required"] = [r for r in dict.fromkeys(S[name].get("required", [])) if r in own]

# ---------------- FX-16 column renames, new keys, currency ----------------
for name, s in S.items():
    if not re.match(r"M\d\d_", name):
        continue
    tn = schema_table(name)
    props = s.get("properties", {})
    for (t, old), new in RENAMES.items():
        if t == tn and old in props:
            props[new] = props.pop(old)
            s["required"] = [new if r == old else r for r in s.get("required", [])]
    if name in NEW_PK:
        old, new = NEW_PK[name]
        props = {new: {"type": "string", "format": "uuid", "description": "Key"}, **props}
        s["properties"] = props
        s.setdefault("required", []).insert(0, new)
    if name in CURRENCY_ADDED:
        props["currency"] = {"type": "string", "minLength": 3, "maxLength": 3, "description": "ISO 4217"}
        s.setdefault("required", []).append("currency")
    if name in ("M23_customers", "M25_suppliers"):
        props["party_id"] = {"type": "string", "format": "uuid", "description": "core.parties"}
    # ---------------- FX-17 server-owned fields are readOnly ----------------
    for k, v in props.items():
        if k in SERVER_OWNED or k == next(iter(props)):
            v["readOnly"] = True

# ---------------- FX-18 paths: wrong path keys, typed PATCH, status enums, errors ----------------
new_paths = {}
for path, item in o["paths"].items():
    p = path
    for name, (old, new) in NEW_PK.items():
        res = name.split("_", 1)[1].replace("_", "-")
        if f"/{name[:3].lower()}/{res}/{{{old}}}" in p:
            p = p.replace(f"{{{old}}}", f"{{{new}}}")
            for op in item.values():
                for prm in op.get("parameters", []):
                    if prm.get("in") == "path" and prm["name"] == old:
                        prm["name"] = new
    if "/m35/api-connectors/{owner_id}" in p:
        p = p.replace("{owner_id}", "{api_connector_id}")
        for op in item.values():
            for prm in op.get("parameters", []):
                if prm.get("in") == "path" and prm["name"] == "owner_id":
                    prm["name"] = "api_connector_id"
    for method, op in item.items():
        ref = None
        if method == "patch":
            get_ref = o["paths"][path].get("get", {}).get("responses", {}).get("200", {}).get("content", {}).get("application/json", {}).get("schema", {}).get("$ref")
            if get_ref:
                op["requestBody"]["content"]["application/merge-patch+json"]["schema"] = {
                    "$ref": get_ref, "description": "Send only the fields to change. status cannot be changed here: use /transitions."}
            op["responses"]["412"] = {"description": "row_version in If-Match is out of date", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Error"}}}}
        if method == "post" and p.endswith("/transitions"):
            states = sorted({t["to"] for t in op["x-transitions"]} | {t["f"] for t in op["x-transitions"]})
            states = [x for x in states if re.fullmatch(r"[A-Z_]+", x)]
            op["requestBody"] = {"required": True, "content": {"application/json": {"schema": {
                "type": "object", "required": ["to"], "properties": {
                    "to": {"type": "string", "enum": states}, "reason": {"type": "string", "maxLength": 300},
                    "row_version": {"type": "integer"}}}}}}
            op.setdefault("parameters", []).append({"name": "Idempotency-Key", "in": "header", "required": True, "schema": {"type": "string"}})
            op["responses"]["409"] = {"description": "Transition not allowed from the current state, or a guard failed", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Error"}}}}
            target = next(iter(o["paths"][path.rsplit("/", 2)[0]]["get"]["responses"]["200"]["content"]["application/json"]["schema"]["properties"]["items"]["items"].values()), None)
            if target:
                sch = S[target.split("/")[-1]]
                if "status" in sch["properties"]:
                    sch["properties"]["status"]["enum"] = states
        for code in ("401", "403", "422", "429"):
            op["responses"].setdefault(code, {"$ref": f"#/components/responses/E{code}"})
    new_paths[p] = item
o["paths"] = new_paths
o["components"]["responses"] = {
    "E401": {"description": "No valid token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Error"}}}},
    "E403": {"description": "Role or company not allowed", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Error"}}}},
    "E422": {"description": "Validation failed (bilingual messages)", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Error"}}}},
    "E429": {"description": "Rate limit", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Error"}}}},
}
o["servers"] = [{"url": "http://localhost:3000", "description": "Local"}, {"url": "https://api.staging.early-arrive.example", "description": "Staging (replace)"}]
o["info"]["version"] = "0.2.0"
o["info"]["description"] = "Generated from the FRDs (v0.1) and corrected by the review in docs/FRD-REVIEW.md. Draft."
# Header for company selection: the token lists allowed companies; the request picks one.
o["components"]["parameters"] = {"CompanyId": {"name": "X-Company-Id", "in": "header", "required": True,
                                               "schema": {"type": "string", "format": "uuid"},
                                               "description": "Company the request works in; must be one of the token's companies."}}
for item in o["paths"].values():
    for op in item.values():
        op.setdefault("parameters", []).insert(0, {"$ref": "#/components/parameters/CompanyId"})

(ROOT / "spec/fixed").mkdir(exist_ok=True)
(ROOT / "spec/fixed/openapi.json").write_text(json.dumps(o, ensure_ascii=False, indent=1))

# ---------------- FX-19 event names: module.object.action ----------------
EVENT_RENAMES = {
    "af.departed": "af.job.departed", "af.arrived": "af.job.arrived", "af.delivered": "af.job.delivered",
    "af.ops_closed": "af.job.ops_closed", "af.closed": "af.job.closed",
    "of.departed": "of.job.departed", "of.arrived": "of.job.arrived", "of.delivered": "of.job.delivered",
    "of.empty_returned": "of.container.empty_returned", "of.ops_closed": "of.job.ops_closed", "of.closed": "of.job.closed",
    "prf.low_margin": "prf.job.low_margin", "prf.unbilled_cost": "prf.job.unbilled_cost",
    "doc.captured": "doc.document.captured", "doc.disposed": "doc.document.disposed", "doc.expiring": "doc.document.expiring",
    "wf.decision": "wf.approval.decided", "wf.escalated": "wf.task.escalated",
    "api.connector": "api.connector.changed", "api.version": "api.connector.versioned",
    "api.dead_letter": "api.message.dead_lettered", "api.circuit": "api.connector.circuit_changed",
    "api.breach": "api.sla.breached", "api.device_reading": "api.device.reading_received",
    "api.device_health": "api.device.health_changed",
}
msgs = a["components"]["messages"]
new_msgs, new_ch = {}, {}
for key, m in msgs.items():
    new = EVENT_RENAMES.get(m["name"], m["name"])
    if new != m["name"]:
        m["x-renamed-from"] = m["name"]
        m["name"] = new
    nk = new.replace(".", "_")
    new_msgs[nk] = m
    new_ch[new] = {"publish": {"operationId": "publish_" + nk, "message": {"$ref": f"#/components/messages/{nk}"}}}
a["components"]["messages"] = new_msgs
a["channels"] = new_ch
a["info"]["version"] = "0.2.0"
(ROOT / "spec/fixed/asyncapi.json").write_text(json.dumps(a, ensure_ascii=False, indent=1))

# Fields still typed by naming rule: a worksheet for module owners
with open(ROOT / "spec/fixed/events-to-confirm.csv", "w", newline="", encoding="utf-8-sig") as f:
    w = csv.writer(f)
    w.writerow(["event", "producer", "phase", "field", "guessed_type", "confirmed_type", "owner_comment"])
    for m in new_msgs.values():
        d = m["payload"]["allOf"][1]["properties"]["data"]["properties"]
        for fn, fv in d.items():
            if fv.get("x-type-from-naming-rule"):
                w.writerow([m["name"], m["x-producer"], m["x-phase"], fn, fv.get("type", ""), "", ""])
unrenamed = sorted(m["name"] for m in new_msgs.values() if len(m["name"].split(".")) != 3)
(ROOT / "spec/fixed/event-renames.json").write_text(json.dumps({"renamed": EVENT_RENAMES, "still_two_part_phase_2_plus": unrenamed}, indent=1))
print("merged schemas split:", MERGED)
print("openapi paths", len(o["paths"]), "events", len(new_msgs), "renamed", len(EVENT_RENAMES), "left for later phases", len(unrenamed))
