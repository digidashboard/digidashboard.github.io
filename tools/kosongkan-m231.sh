#!/usr/bin/env bash
# Kosongkan data M231 (bekas M229) supaya toko mulai dari awal. Hanya untuk M231.
# Jalankan di Google Cloud Shell:
#   bash <(curl -sL https://raw.githubusercontent.com/digidashboard/digidashboard.github.io/main/tools/kosongkan-m231.sh)
# Tetap disimpan: akun admin utama + biodatanya, price list, promo, tarif insentif, pemetaan SKU, status toko.
# Semua data dicadangkan ke Cloud Shell sebelum ada yang dihapus.
set -euo pipefail
export TOKEN=$(gcloud auth print-access-token)
python3 - <<'PY'
import json, os, time, urllib.request, urllib.error, urllib.parse
P='digimap-m229-110943'; T=os.environ['TOKEN']
ROOT=f'projects/{P}/databases/(default)/documents'
FS='https://firestore.googleapis.com/v1/'+ROOT
IT=f'https://identitytoolkit.googleapis.com/v1/projects/{P}/accounts'
def call(method, url, body=None):
    req=urllib.request.Request(url, data=json.dumps(body).encode() if body is not None else None, method=method,
        headers={'Content-Type':'application/json','Authorization':'Bearer '+T,'X-Goog-User-Project':P})
    try:
        with urllib.request.urlopen(req) as r: return json.loads(r.read() or b'{}')
    except urllib.error.HTTPError as e: raise SystemExit(f'GAGAL, proses dihentikan.\n{method} {url}\n{e.read().decode()}')
tty=open('/dev/tty')
def ask(t): print(t, end='', flush=True); return tty.readline().strip()
def pages(fn, key):
    out=[]; tok=''
    while True:
        r=fn(tok); out+=r.get(key,[]); tok=r.get('nextPageToken','')
        if not tok: return out
def val(d,k): return next(iter(d.get('fields',{}).get(k,{'':''}).values()))
print('== Membaca data M231 ==')
cols=pages(lambda t: call('POST', FS+':listCollectionIds', {'pageSize':100,**({'pageToken':t} if t else {})}), 'collectionIds')
data={c: pages(lambda t: call('GET', f'{FS}/{c}?pageSize=100'+('&pageToken='+urllib.parse.quote(t) if t else '')), 'documents') for c in cols}
accts=pages(lambda t: call('GET', IT+':batchGet?maxResults=500'+('&nextPageToken='+urllib.parse.quote(t) if t else '')), 'users')
did=lambda d: d['name'].rsplit('/',1)[1]
admins=sorted([d for d in data.get('users',[]) if val(d,'role')=='admin'], key=lambda d: d['createTime'])
if not admins: raise SystemExit('Tidak ada akun admin yang ditemukan. Tidak ada yang dihapus.')
print('\nAkun admin:')
for i,d in enumerate(admins): print(f"  {i+1}. {val(d,'username')} ({val(d,'name')})"+('  <- dibuat paling awal' if i==0 else ''))
n=ask('Nomor akun admin utama yang DIPERTAHANKAN [1]: ') or '1'
if not n.isdigit() or not 1<=int(n)<=len(admins): raise SystemExit('Nomor tidak cocok. Tidak ada yang dihapus.')
me=admins[int(n)-1]; uid=did(me); bio=val(me,'bioId')
if uid not in [a['localId'] for a in accts]: raise SystemExit('Akun login admin itu tidak ditemukan. Tidak ada yang dihapus.')
KEEP={'users':{uid},'pricelist':None,'public':None,'config':{'bonus','skuMap'}}
if bio: KEEP.update({c:{bio} for c in ('biodata','biodataPublic','biodataPhoto')})
keep=lambda c,d: c in KEEP and (KEEP[c] is None or did(d) in KEEP[c])
hapus={c:[d['name'] for d in l if not keep(c,d)] for c,l in data.items()}
akun=[a['localId'] for a in accts if a['localId']!=uid]
print('\nYang akan dihapus:')
for c in sorted(hapus):
    if hapus[c]: print(f'  {c}: {len(hapus[c])} dokumen')
print(f'  akun login: {len(akun)}')
print(f"Yang tetap: akun {val(me,'username')}, price list, promo, tarif insentif")
if ask('\nKetik KOSONGKAN M231 untuk lanjut: ')!='KOSONGKAN M231': raise SystemExit('Dibatalkan. Tidak ada yang dihapus.')
f=os.path.expanduser(time.strftime('~/cadangan-m231-%Y%m%d-%H%M%S.json'))
with open(f,'w') as h: json.dump({'data':data,'akun':[{k:a.get(k) for k in ('localId','email','createdAt')} for a in accts]}, h)
os.chmod(f,0o600)
if sum(len(l) for l in json.load(open(f))['data'].values())!=sum(len(l) for l in data.values()): raise SystemExit('Cadangan tidak lengkap. Tidak ada yang dihapus.')
print(f'== Cadangan tersimpan: {f} ==')
names=[x for l in hapus.values() for x in l]
for i in range(0,len(names),200):
    call('POST', FS+':commit', {'writes':[{'delete':x} for x in names[i:i+200]]}); print(f'  {min(i+200,len(names))}/{len(names)} dokumen')
if any(did(d)=='bonus' for d in data.get('config',[])):   # tunjangan per nama staff lama
    call('PATCH', FS+'/config/bonus?updateMask.fieldPaths=tunjangan&currentDocument.exists=true', {'fields':{'tunjangan':{'mapValue':{'fields':{}}}}})
for i in range(0,len(akun),500):
    r=call('POST', IT+':batchDelete', {'localIds':akun[i:i+500],'force':True})
    if r.get('errors'): print('  Sebagian akun login gagal dihapus:', len(r['errors']))
print('\n== SELESAI. M231 sudah kosong dan siap dipakai. ==')
PY
