#!/usr/bin/env python3
"""Lets the health workflow pass on backup messages: patch-health-workflow.py exported.json > patched.json"""
import json, sys
doc = json.load(open(sys.argv[1])); wf = doc[0] if isinstance(doc, list) else doc
node = next(n for n in wf["nodes"] if n["name"] == "Check token & describe")
code = node["parameters"]["jsCode"]
anchor = "  const b = it.json.body || {};\n"
assert code.count(anchor) == 1 and "'backup'" not in code
node["parameters"]["jsCode"] = code.replace(anchor, anchor + """  if (b.kind === 'backup') {
    out.push({ json: { text: String(b.text || '').slice(0, 300).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;') } });
    continue;
  }
""")
json.dump(doc, sys.stdout, ensure_ascii=False, indent=2)
