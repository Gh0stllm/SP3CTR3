import assert from 'node:assert/strict'
import {openSync, readSync, closeSync, readFileSync, statSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {keccak256, concat, toBeHex, ZeroHash} from 'ethers'
import {ROOT, ARCHIVE, details, decode} from './mint-archive.mjs'
import manifest from '../mainnet/packets.json' with {type:'json'}
import offsets from './mint-offsets.json' with {type:'json'}

const file = process.argv[2] ?? 'local/parts.bin'
assert.equal(statSync(file).size,manifest.encodedBytes)
assert.equal(ROOT,manifest.root)
assert.equal(ARCHIVE,'0x'+manifest.sha256)
const contract = readFileSync(new URL('../contracts/src/InscribedKeepers.sol',import.meta.url),'utf8')
for(const pin of [ROOT, ARCHIVE]) assert.ok(contract.includes(pin))
const fd = openSync(file,'r')
function part(k) {
  const buf = Buffer.alloc(offsets[k+1]-offsets[k])
  assert.equal(readSync(fd,buf,0,buf.length,offsets[k]),buf.length)
  return buf
}
const tree=Array(65536).fill(ZeroHash)
for(let k=0;k<25000;k++)
  tree[32768+k]=keccak256(concat([toBeHex(k,4),keccak256(part(k))]))
for(let n=32767;n;n--) tree[n]=keccak256(concat([tree[2*n],tree[2*n+1]]))
assert.equal(tree[1],ROOT)
assert.equal(manifest.files.length,500)
for(let n=0;n<500;n++) {
  const hash=createHash('sha256')
  for(let id=10*n+1;id<=10*n+10;id++){
    const chunks=[]
    for(let k=5*id-5;k<5*id;k++){
      for(let i=32768+k;i>1;i>>=1) chunks.push(Buffer.from(tree[i^1].slice(2),'hex'))
      chunks.push(part(k))
    }
    const frame=Buffer.concat(chunks)
    hash.update(frame)
    if([1,13,3608,3609,3614,3615,4594,4595,5000].includes(id)){
      assert.equal(decode(id,frame).length,5)
      frame[0]^=1
      assert.throws(()=>decode(id,frame),/proof/)
    }
  }
  assert.equal(hash.digest('hex'),manifest.files[n].sha256,manifest.files[n].file)
}
closeSync(fd)
console.log('PASS: 25,000 leaves, 500 pack hashes, boundary and corruption checks', ROOT)
console.log('Keeper 13',details(13))
