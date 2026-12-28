const fs=require('fs'),{execFileSync}=require('child_process')
fs.mkdirSync("proof",{recursive:true})
const sources=Object.fromEntries(fs.readdirSync('src',{recursive:true}).filter(x=>x.endsWith('.sol')).map(name=>[name,{content:fs.readFileSync('src/'+name,'utf8')}]))
const settings={evmVersion:'shanghai',viaIR:true,optimizer:{enabled:true,runs:200},outputSelection:{'*':{'*':['abi','evm.bytecode.object','evm.deployedBytecode.object']}}}
const compiler=process.env.SOLC||'solc'
const data=JSON.parse(execFileSync(compiler,['--standard-json'],{input:JSON.stringify({language:'Solidity',sources,settings}),maxBuffer:16000000}))
for(const m of data.errors||[])if(m.severity==='error')throw Error(m.formattedMessage)
const out={}
for(const src of Object.values(data.contracts))for(const [key,{abi,evm}] of Object.entries(src)){
 if(!['InscribedKeepers','KeeperModels','ModelStore','A10Usage','LocalFeed','RejectingFund','PageBatch'].includes(key))continue
 const size=evm.deployedBytecode.object.length/2,init=evm.bytecode.object.length/2
 if(size>24576||init+512>49152)throw Error(key+' exceeds the EVM limit')
 console.log(key,size,'bytes, creation code',init)
 out[key]={abi,code:'0x'+evm.bytecode.object,size}
}
fs.writeFileSync('proof/artifacts.json',JSON.stringify(out))
