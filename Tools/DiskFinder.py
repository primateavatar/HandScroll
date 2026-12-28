"""Write Finder metadata for the read-only HFS+ installation view without a writable mount."""
from datetime import timedelta
from pathlib import Path
import struct
import subprocess
import sys
from ds_store import DSStore
from mac_alias import Alias, TargetInfo, VolumeInfo, ALIAS_FIXED_DISK, ALIAS_KIND_FILE
from mac_alias.utils import mac_epoch

source, output = map(Path,sys.argv[1:])
name = 'Fingermouse'
def make_alias(volume, created, folder, cnid):
    vol = VolumeInfo(name,mac_epoch+timedelta(seconds=volume),b'H+',ALIAS_FIXED_DISK,0,bytes(2),
                     posix_path='/Volumes/'+name)
    file = TargetInfo(ALIAS_KIND_FILE,'Install.tiff',folder,cnid,mac_epoch+timedelta(seconds=created),
                      bytes(4),bytes(4),folder_name='.background',cnid_path=[folder],
                      carbon_path=b'Fingermouse:.background:\0Install.tiff',posix_path='/.background/Install.tiff')
    return Alias(volume=vol,target=file).to_bytes()

placeholder=make_alias(3000000000,3000000000,9999,9998)
with DSStore.open(str(source/'.DS_Store'),'w+') as db:
    db['.']['vSrn']=('long',1)
    db['.']['icvl']=('type',b'icnv')
    db['.']['bwsp']=dict(ShowStatusBar=False,ShowPathbar=False,ShowToolbar=False,ShowTabView=False,
                         ShowSidebar=False,ContainerShowSidebar=False,SidebarWidth=0,
                         WindowBounds='{{202, 134}, {640, 424}}')
    db['.']['icvp']=dict(viewOptionsVersion=1,backgroundType=2,backgroundImageAlias=placeholder,
                         backgroundColorRed=0.72,backgroundColorGreen=0.60,backgroundColorBlue=1.0,
                         gridOffsetX=0.0,gridOffsetY=0.0,gridSpacing=100.0,arrangeBy='none',showItemInfo=False,
                         showIconPreview=True,scrollPositionX=0.0,scrollPositionY=0.0,
                         iconSize=96.0,textSize=13.0,labelOnBottom=True)
    db['Applications']['Iloc']=(486,239)
    db['Fingermouse.app']['Iloc']=(154,239)

subprocess.run(['hdiutil','makehybrid','-hfs','-hfs-volume-name',name,'-o',str(output),str(source)],check=True)
raw=bytearray(output.read_bytes())
def word(i): return struct.unpack_from('>I',raw,i)[0]
def short(i): return struct.unpack_from('>H',raw,i)[0]
# Read the actual catalog IDs assigned by DiscRecording, never the staging directory IDs.
headers=[i for i in range(0,len(raw),512) if raw[i:i+4]==b'H+\0\4' and raw[i+8:i+12]==b'cerd']
if len(headers)!=2: raise ValueError('Unsupported volume layout')
v=headers[0]
catalog=v-1024+word(v+288)*word(v+40)
end=catalog+word(v+292)*word(v+40)
def entry(label,parent,kind):
    key=struct.pack('>IH',parent,len(label))+label.encode('utf-16-be')
    i=raw.index(key,catalog,end)+len(key)
    if short(i)!=kind: raise ValueError('Unexpected catalog record')
    return i

root=entry(name,1,1)
folder=word(entry('.background',2,1)+8)
tiff=entry('Install.tiff',folder,2)
link=entry('Applications',2,2)
if raw[link+48:link+56]!=b'slnkrhap': raise ValueError('Missing Applications link')
alias=make_alias(word(root+12),word(tiff+12),folder,word(tiff+8))
if len(placeholder)!=len(alias) or raw.count(placeholder)!=1: raise ValueError('Incorrect background reference')
raw=raw.replace(placeholder,alias)
# Root custom icon and Finder's open-folder hint in both HFS+ headers.
struct.pack_into('>H',raw,root+56,short(root+56)|0x0400)
for h in headers: struct.pack_into('>I',raw,h+88,2)
output.write_bytes(raw)
