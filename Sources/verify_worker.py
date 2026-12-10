#!/usr/bin/env python3
"""Exercise the real local provider; requires installed English/Chinese models."""
import json
from pathlib import Path
import subprocess
import sys
worker=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]/'outputs/MailTrans.app/Contents/MacOS/TranslationWorker'
def run(payload):
    result=subprocess.run([str(worker)],input=json.dumps(payload),text=True,capture_output=True,timeout=120)
    return result.returncode,json.loads(result.stdout)
code,result=run({'provider':'apple-local','texts':['The workshop has moved to Thursday morning. Please bring the revised schedule.','The revised budget includes travel expenses and two additional monitors.','这段原本是中文，应当原样保留。']})
assert code==0 and result['provider']=='apple-local',result
text=result['translations']
assert len(text)==3 and ('周四' in text[0] or '星期四' in text[0]) and '预算' in text[1],text
assert text[2]=='这段原本是中文，应当原样保留。'
code,result=run({'provider':'future-service','texts':['Hello tomorrow.']})
assert code==4 and result['errorCode']=='provider_unavailable' and 'translations' not in result
code,result=run({'texts':[100]})
assert code==1 and result['errorCode']=='translation_failed' and 'translations' not in result
code,result=run({'texts':['x'*10001]})
assert code==1 and result['errorCode']=='translation_failed'
# Mixed languages: installed pairs translate; a missing pair keeps an annotated original instead of failing the message.
english='The workshop has moved to Thursday morning. Please bring the revised schedule.'
french='Nous avons reporte la reunion de vendredi a lundi prochain en raison de la fermeture du bureau.'
code,probe=run({'provider':'apple-local','texts':[french]})
french_missing=code==2 and probe.get('errorCode')=='model_missing'
code,result=run({'provider':'apple-local','texts':[english,french]})
assert code==0 and len(result['translations'])==2,result
if french_missing:
    assert ('周四' in result['translations'][0] or '星期四' in result['translations'][0]),result
    assert result['translations'][1].startswith('〔原文保留：需要') and french in result['translations'][1],result
else:
    assert result['translations'][1]!=french,result
# Nothing usable still fails so the host can open language setup.
if french_missing:
    code,result=run({'provider':'apple-local','texts':[french]})
    assert code==2 and result['errorCode']=='model_missing' and result.get('source')=='fr',result
print('PASS: real Apple translation, ordered batches, Chinese preservation, partial missing-model handling, explicit provider selection and invalid input')
