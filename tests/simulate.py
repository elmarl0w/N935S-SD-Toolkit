"""Control flow only. No runtime phone access, no block device or external firmware."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from build import entry_table, render, sha
from layout import STOCK, TARGET

if not __debug__:
    raise RuntimeError("Run without -O so assertions are active")
dash = shutil.which("dash") or str(Path(os.environ.get("ProgramFiles", "C:/Program Files")) / "Git/usr/bin/dash.exe")
assert sha(entry_table(STOCK)) == "e41029428530f00b0e1b13559ca40896735be98d6ca03486d5dcbc0c94072816"
assert sha(entry_table(TARGET)) == "fab565a85b833d8274d5f472852333c48c9c1e43b9357f662795362a4f88b65a"
code = {}
for number in range(1, 5):
 key = f"{number:02}"
 s = render(number).decode()
 subprocess.run([dash, "-n"], input=s.encode(), check=True)
 assert not any(token in s for token in ['adb ','python','bootdevice/','umount -f','reboot recovery;','function '])
 assert not re.search(r'of=/dev/block/(sda3|sda10|sdd1)\b',s)
 code[key]=s
assert len(code)==4
assert '--delete=' not in code['03'] and 'format_ext 16\nformat_ext 18\nformat_ext 17\nformat_ext 20' in code['03']
assert 'mkfs.f2fs /dev/block/sda23' in code['03']
assert code['02'].count('"$sg" "$@" "$disk"')==1
assert '"$sg" "$@" "$disk"' not in code['01']
assert 'arm-' not in code['01']
assert '1559805' in code['04'] and '114381' in code['04']
print('STATIC: 4 rendered scripts OK',flush=True)
stub=r'''
state=$1
boot=$2
fault=$3
root=./card
sd=.
dir=./tmp
disk=./fake/sda
log=./log
sg=simsg
systemzip=systemfile
vendorzip=vendorfile
checksd() { :; }
msg() { echo "$*"; }
sync() { :; }
touch() { :; }
power() { [ "$fault" != low ] || stop low; }
radio_idle() { :; }
isolated() { [ "$fault" != busy ]; }
release_mounts() { :; }
roms() { [ "$fault" != rom ] || stop wrongROM; }
extract_installers() { :; }
df() { echo "a 1 1 999999 2% /test"; }
verify() { :; }
check_service() { :; }
gpt() { [ "$fault" != badgpt ] || stop badgpt; }
save_part() { echo "$1" >"$run/$1.img"; }
save_gpt() { echo GPT >"$run/$1.img"; }
verify_backup() { [ "$fault" != corrupt ] || stop badbackup; }
dd() { echo "$2" >>./io; }
stat() { case "$3" in *OMR.img) echo 10485760;; *NAD_FW.img) echo 20971520;; *NAD_REFER.img) echo 1048576;; esac; }
mke2fs() { echo "$4" >>./io; [ "$fault" != mkerr ]; }
mkfake() { echo "$1" >>./io; }
blkid() { case "$1" in *23) echo 'TYPE="f2fs"';; *) echo 'TYPE="ext4"';; esac; }
simsg() {
  if [ "$1" = --pretend ]; then
    [ "$fault" != plan ] || return 1
    cat ./plan
  else
    echo "TABLE $*" >>./io
  fi
}
'''
def mock(key):
 s=code[key]
 lib=s[s.index('msg() {'):s.index('# entry')]
 lib=lib[:lib.index('match() (')]+lib[lib.index('valid_report() {'):]
 body=s.split('gpt "$state"\n',1)[1]
 if key=='01':body=body[body.index('partition_plan() {'):]
 if key=='04':
  body=body[:body.index('grep -Eq')]+body[body.index('mark "$run/phase" installing'):]
  body=body[:body.index('install_one() {')]+'''install_one() { echo "$1" >>./io; [ "$fault" != badsystem ] || stop sysfail; }
'''+body[body.index('install_one SYSTEM'):]
  body=body[:body.index('note "Checking BOOT')]+body[body.index('mark "$run/phase" done'):]
 s='#!/bin/sh\nPATH=/usr/bin:/bin\nstage='+key+'\n'+lib+stub+'\ngpt "$state"\n'+body
 s=s.replace('mkfs.f2fs','mkfake').replace('/dev/block/','./fake/').replace('/sys/','./fake/sys/').replace('/proc/','./fake/proc/')
 assert not any(x in s for x in ('/dev/block','/sbin/','/external_sd','/tmp/','mkfs.','sgdisk','/sys/block/','/system/bin'))
 return s
plan = "".join(
    f"  {i}  {a}  {a + n - 1}  0 MiB  0700  {label}\n"
    for i, (label, a, n) in TARGET.items() if i >= 16
) + "No problems found.\n"
assert 'VENDOR' in plan
count=0
def simulate(route):
 global count
 with tempfile.TemporaryDirectory(dir='.') as t:
  path=Path(t)
  for n in ('card','tmp','fake'):(path/n).mkdir()
  (path/'plan').write_bytes(plan.encode())
  for n in code:(path/(n+'.sh')).write_bytes(mock(n).encode())
  def step(n,layout,b,expected,fault='ok'):
   global count
   boot='aaaaaaaa-1111-2222-3333-44444444444'+str(b)
   r=subprocess.run([dash,n+'.sh',layout,boot,fault],cwd=t,capture_output=True,timeout=40)
   result=r.stdout.decode(errors='replace')
   assert expected in result and ((r.returncode==0)==('PASS' in expected)),(n,layout,b,expected,result,r.stderr)
   count+=1
   print(count,n,layout,b,fault,result.splitlines()[-1],flush=True)
  def io():return (path/'io').read_text().splitlines() if (path/'io').exists() else []
  step('01',route,1,'wrongROM','rom')
  step('01',route,1,'PASS')
  assert not io()
  if route=='stock':
   step('02',route,2,'run 01')
   step('02',route,1,'busy','busy')
   step('02',route,1,'preview failed','plan')
   step('02',route,1,'low','low')
   assert not io()
   step('02',route,1,'PASS')
   assert len(io())==1 and io()[0].count('--delete=')==8 and '--delete=15' not in io()[0]
   step('03','target',1,'reboot recovery')
   b=2
  else:
   step('02',route,1,'already TARGET')
   assert not io()
   b=1
  step('03','target',b,'badbackup','corrupt')
  step('03','target',b,'PASS')
  rows=io()
  assert rows[-5:]==['./fake/sda'+str(x) for x in (16,18,17,20,23)],rows
  assert len(rows)==(9 if route=='stock' else 5)
  step('03','target',b,'no fresh')
  step('04','target',b,'reboot recovery')
  step('04','target',b+1,'PASS')
  assert io()[-2:]==['SYSTEM','VENDOR']
  step('04','target',b+1,'requires successful')
simulate('target')
simulate('stock')
print('TOTAL',count)
