use revm::{Evm,InMemoryDB,primitives::{address,Address,AccountInfo,Bytecode,Bytes,U256,SpecId,TxKind,ExecutionResult}};
use serde_json::{json,Value};
use std::io::{self,BufReader,BufRead,Read,Write};
use std::fs::File;
fn main(){
 let creator=address!("1234567890123456789012345678901234567890");
 let last:u64=std::env::args().nth(2).expect("driver index").parse().unwrap();
 assert!((835..65536).contains(&last));
 let driver=creator.create(last);
 let target=format!("0x{}",hex::encode(driver));let mut db=InMemoryDB::default();
 let mut f=BufReader::with_capacity(262144,File::open(std::env::args().nth(1).expect("image")).unwrap());
 for index in 0..=last {
   let mut h=[0;6];f.read_exact(&mut h).unwrap();
   let nonce=u32::from_be_bytes(h[..4].try_into().unwrap()) as u64;
   assert_eq!(nonce,index);
   let n=u16::from_be_bytes(h[4..].try_into().unwrap()) as usize;
   assert!(n<=24576 && n>0);
   let mut b=vec![0u8;n]; f.read_exact(&mut b).unwrap();
   let code=Bytecode::new_raw(Bytes::from(b));
   db.insert_account_info(creator.create(nonce),AccountInfo::new(U256::ZERO,1,code.hash_slow(),code));
 }
 assert!(f.fill_buf().unwrap().is_empty());
 let db=std::sync::Arc::new(db);
 let count=std::env::var("VM_WORKERS").unwrap_or("3".into()).parse::<usize>().unwrap().clamp(1,8);
 let binary=std::env::args().nth(3).as_deref()==Some("--local-pipe");
 enum Input {Json(String), Direct(u64,u64,Vec<u8>)}
 let (tx,rx)=std::sync::mpsc::sync_channel::<Input>(24);
 let input=std::sync::Arc::new(std::sync::Mutex::new(rx));
 let mut handles=vec![];
 for _ in 0..count {
  let db=db.clone();let input=input.clone();let target=target.clone();
  handles.push(std::thread::spawn(move||{
 let mut evm=Evm::builder().with_ref_db(db.as_ref()).with_spec_id(SpecId::PRAGUE)
   .modify_cfg_env(|cfg| cfg.chain_id=1)
   .modify_block_env(|block| {block.gas_limit=U256::from(120000000u64);block.basefee=U256::ZERO;})
   .modify_tx_env(|tx| {tx.caller=Address::ZERO;tx.transact_to=TxKind::Call(driver);tx.gas_price=U256::ZERO;tx.chain_id=Some(1);}).build();

  loop{
   let line=match input.lock().unwrap().recv(){Ok(x)=>x,Err(_)=>break};
   let t=evm.tx_mut();
   let number=match line {
    Input::Direct(number,cap,raw)=>{t.gas_limit=cap;t.data=Bytes::from(raw);number},
    Input::Json(line)=>{
   let req:Value=serde_json::from_str(&line).unwrap();
   let id=&req["id"];
   let p=&req["params"][0];
   assert_eq!(req["method"],"eth_call");assert_eq!(p["to"],json!(target));
   t.gas_limit=u64::from_str_radix(&p["gas"].as_str().unwrap()[2..],16).unwrap();
   t.data=Bytes::from(hex::decode(&p["data"].as_str().unwrap()[2..]).unwrap());
    id.as_u64().unwrap()
   }};
   let id=number;
   let now=std::time::Instant::now();
   let result=evm.transact();
   let micros=now.elapsed().as_micros();
   if binary {
    let (ok,gas,data)=match result {
     Ok(r)=>match r.result {
      ExecutionResult::Success{gas_used,output,..}=>(true,gas_used,output.into_data()),
      other=>(false,other.gas_used(),Bytes::new())
     },
     Err(_)=>(false,0,Bytes::new())
    };
    let mut out=io::stdout().lock();
    for v in [number,gas,micros as u64,ok as u64,data.len() as u64]{out.write_all(&v.to_be_bytes()).unwrap()}
    out.write_all(&data).unwrap();out.flush().unwrap();
    continue;
   }
   let reply=match result {
    Ok(r)=>match r.result {
      ExecutionResult::Success{gas_used,output,..}=>json!({"jsonrpc":"2.0","id":id,"result":format!("0x{}",hex::encode(output.data())),"gasUsed":gas_used,"evmUs":micros}),
      err=>json!({"jsonrpc":"2.0","id":id,"error":format!("{:?}",err),"gasUsed":err.gas_used(),"evmUs":micros})
    },
    Err(e)=>json!({"jsonrpc":"2.0","id":id,"error":format!("{:?}",e)})
   };

   println!("{}",reply);
  }
  }));
 }
 let mut w=io::BufWriter::new(io::stdout().lock());
 writeln!(w,"{}",json!({"driver":target,"contracts":last+1})).unwrap();w.flush().unwrap();
 drop(w);
 if binary {
  let mut input=io::stdin().lock();let mut h=[0u8;24];
  while input.read_exact(&mut h).is_ok(){
   let id=u64::from_be_bytes(h[0..8].try_into().unwrap());
   let gas=u64::from_be_bytes(h[8..16].try_into().unwrap());
   let n=u64::from_be_bytes(h[16..24].try_into().unwrap()) as usize;
   assert!((1..=120000000).contains(&gas) && n <= 16777216);
   let mut b=vec![0;n];input.read_exact(&mut b).unwrap();
   if tx.send(Input::Direct(id,gas,b)).is_err(){break}
  }
 } else {
  for line in io::stdin().lock().lines(){
   if tx.send(Input::Json(line.unwrap())).is_err(){break}
  }
 }
 drop(tx);
 for h in handles{h.join().unwrap();}
}
