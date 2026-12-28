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
 let mut evm=Evm::builder().with_db(db).with_spec_id(SpecId::PRAGUE)
   .modify_cfg_env(|cfg| cfg.chain_id=1)
   .modify_block_env(|block| {block.gas_limit=U256::from(120000000u64);block.basefee=U256::ZERO;})
   .modify_tx_env(|tx| {tx.caller=Address::ZERO;tx.transact_to=TxKind::Call(driver);tx.gas_price=U256::ZERO;tx.chain_id=Some(1);}).build();
 let mut w=io::BufWriter::new(io::stdout().lock());
 writeln!(w,"{}",json!({"driver":target,"contracts":last+1})).unwrap();w.flush().unwrap();
 for line in io::stdin().lock().lines(){
   let Ok(l)=line else{break};
   let req:Value=serde_json::from_str(&l).unwrap();
   let id=&req["id"];
   let p=&req["params"][0];
   assert_eq!(req["method"],"eth_call");   let reader=creator.create(p["reader"].as_u64().unwrap());
   let page=creator.create(p["page"].as_u64().unwrap());
   let t=evm.tx_mut();
   t.gas_limit=u64::from_str_radix(&p["gas"].as_str().unwrap()[2..],16).unwrap();
   t.transact_to=TxKind::Call(reader);
   let mut arg=vec![0u8;12];
   arg.extend_from_slice(page.as_slice());
   arg.extend_from_slice(&hex::decode(p["data"].as_str().unwrap()).unwrap());
   t.data=Bytes::from(arg);
   let now=std::time::Instant::now();
   let result=evm.transact();
   let micros=now.elapsed().as_micros();
   let reply=match result {
    Ok(r)=>match r.result {
      ExecutionResult::Success{gas_used,output,..}=>json!({"jsonrpc":"2.0","id":id,"result":format!("0x{}",hex::encode(output.data())),"gasUsed":gas_used,"evmUs":micros}),
      err=>json!({"jsonrpc":"2.0","id":id,"error":format!("{:?}",err),"gasUsed":err.gas_used(),"evmUs":micros})
    },
    Err(e)=>json!({"jsonrpc":"2.0","id":id,"error":format!("{:?}",e)})
   };
   if writeln!(w,"{}",reply).and_then(|_|w.flush()).is_err(){break}
 }
}
