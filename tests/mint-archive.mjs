// Executable A10 pages. The browser chat loader has a separate, pinned SPZ data source.
import {keccak256,hexlify} from 'ethers'
import offsets from './mint-offsets.json' with {type:'json'}
export const ROOT='0x2917daee309771157c704aa3100dc22086206952292318eae09a90ddbfbb62ef'
export const BASE='/packets/a10-3512-exec/'
export const PARTS=5
export const ARCHIVE='0x5c6b4deece9227af42320389fa6d40c3bbe66e3a19b8ead3dcef160df21d9b13'
export class Unavailable extends Error {}
export function valid(id){
 if(!Number.isInteger(id)||id<1||id>5000)throw Error('Choose a Keeper from 1 to 5,000.')
}
export function allocation(id,part){
 valid(id)
 if(!Number.isInteger(part)||part<0||part>4)throw Error('Invalid inscription step.')
 const i=id-1
 if(part<3)return [i+part*10000,i+part*10000+5000]
 if(part===4)return [38608+i,43608+i]
 const out=[30000+i]
 if(i<3608)out.push(35000+i)
 else if(i<3614)out.push(49014+i-3608)
 else if(i>=4594)out.push(48608+i-4594)
 return out
}
const length=k=>offsets[k+1]-offsets[k]
const offset=k=>offsets[k]+480*k
export function details(id){
 valid(id)
 const k=5*(id-1)
 return {bytes:offsets[k+5]-offsets[k],pages:[0,1,2,3,4].flatMap(j=>allocation(id,j)),parts:[0,1,2,3,4].map(j=>length(k+j))}
}
export function frame(id){
 valid(id)
 const i=Math.floor((id-1)/10),k=(id-1)*5,base=offset(i*50)
 return {file:String(i).padStart(3,'0')+'.bin',start:offset(k)-base,end:offset(k+5)-base-1,
  size:offset(i*50+50)-base,k}
}
export function validate(k,{bytes,proof}){
 if(!Number.isInteger(k)||k<0||k>=25000||!(bytes instanceof Uint8Array)||bytes.length!==length(k)||!Array.isArray(proof)||proof.length!==15)
  throw Error('Invalid packet length or proof depth.')
 const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength)
 let at=0
 for(const expected of allocation(Math.floor(k/5)+1,k%5)){
  if(at+6>bytes.length||view.getUint32(at)!==expected)throw Error('Unexpected A10 page index.')
  const size=view.getUint16(at+4)
  if(!size||size>24576||at+6+size>bytes.length)throw Error('Invalid A10 page length.')
  at+=size+6
 }
 if(at!==bytes.length)throw Error('Extra page bytes.')
 let h=keccak256('0x'+k.toString(16).padStart(8,'0')+keccak256(bytes).slice(2))
 for(let j=0;j<15;j++){
  const sibling=proof[j]
  if(typeof sibling!=='string'||!/^0x[0-9a-fA-F]{64}$/.test(sibling))throw Error('Invalid proof.')
  h=keccak256(((k>>j)&1)?sibling+h.slice(2):h+sibling.slice(2))
 }
 if(h!==ROOT)throw Error('Keeper proof does not match the executable A10 release.')
}
export function decode(id,raw){
 const {k,start,end}=frame(id)
 if(!(raw instanceof Uint8Array)||raw.length!==end-start+1)throw Error('Unexpected inscription data length.')
 let pos=0
 const packets=[]
 for(let i=k;i<k+5;i++){
  const proof=[]
  for(let j=0;j<15;j++,pos+=32)proof.push(hexlify(raw.subarray(pos,pos+32)))
  const bytes=raw.subarray(pos,pos+length(i));pos+=bytes.length
  validate(i,{bytes,proof});packets.push({bytes,proof})
 }
 return packets
}
export async function remoteParts(id){
 const {file,start,end,size}=frame(id)
 let response,raw
 try{
  response=await fetch(BASE+file,{headers:{Range:'bytes='+start+'-'+end},credentials:'omit',referrerPolicy:'no-referrer',redirect:'error',signal:AbortSignal.timeout(20000)})
  if(![200,206].includes(response.status))throw Error()
  const expected=response.status===200?size:end-start+1
  if(response.headers.has('content-length')&&Number(response.headers.get('content-length'))!==expected)throw Error()
  raw=new Uint8Array(await response.arrayBuffer())
 }catch{throw new Unavailable('The A10 inscription files are unavailable. No transaction was submitted.')}
 if(response.status===206 && response.headers.get('content-range')!=='bytes '+start+'-'+end+'/'+size)throw Error('Unexpected packet range.')
 if(response.status===200){
  if(raw.length!==size)throw Error('Incomplete packet file.')
  raw=raw.slice(start,end+1)
 }
 return decode(id,raw)
}
