// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import {IWorkKeepers, GuildTools} from "./WorkDesk.sol";

import {KeeperPolicy} from "./KeeperPolicy.sol";
interface IERC1271P {function isValidSignature(bytes32 h, bytes calldata sig) external view returns (bytes4);}
library Auth {
    function key(bytes32 h, bytes calldata sig) internal pure returns(address who){
        if(sig.length!=65)return address(0);
        uint8 v=uint8(sig[64]); bytes32 s=bytes32(sig[32:64]);
        if((v!=27&&v!=28)||uint256(s)>0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0)return address(0);
        return ecrecover(h,v,bytes32(sig[:32]),s);
    }
    function authorized(address who,bytes32 digest,bytes calldata sig) internal view returns(bool){
        if(who==address(0))return false;
        if(sig.length==0)return msg.sender==who;
        if(who.code.length==0)return key(digest,sig)==who;
        (bool ok,bytes memory r)=who.staticcall{gas:250000}(abi.encodeCall(IERC1271P.isValidSignature,(digest,sig)));
        return ok && r.length>=32 && bytes4(r)==0x1626ba7e;
    }
    function typed(bytes32 h)internal view returns(bytes32){
        bytes32 domain=keccak256(abi.encode(keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
            keccak256("Keeper Guild"),keccak256("3"),block.chainid,address(this)));
        return keccak256(abi.encodePacked(hex"1901",domain,h));
    }
}
struct Pact {
    uint256 keeper;
    uint256 version;
    address owner;
    address payee;
    uint256 fee;
    uint256 nonce;
    uint256 until;
}
library Terms {
    // The alternate payment policy is immutable and part of both parties' agreement.
    bytes32 internal constant PLAN=keccak256("GH 50/30/20; after 30m USDG 50/operator 30/reserve 20/treasury");
    function id(address world,address desk,address market,Pact memory p) internal pure returns(bytes32){
        return keccak256(abi.encode(uint256(1),world,desk,uint256(4663),market,p,PLAN));
    }
}
contract TaskDesk is GuildTools, KeeperPolicy {
    function _authority(uint16 id) internal view override returns(address,uint256){return(world.ownerOf(id),world.holderVersion(id));}
    function canonicalWork(uint256 id,bytes calldata input)external pure returns(bytes memory){
        if(id<1||id>5000||input.length==0||input.length>1088)revert InvalidKeeperWork();
        return _work(uint8((id-1)%8),input);
    }
    IWorkKeepers public immutable world;
    struct Grant {address worker;uint256 until;uint256 version;bytes32 data;}
    mapping(uint256=>uint256) public sequence;
    mapping(uint256=>bytes32) public active;
    mapping(bytes32=>Grant) public grants;
    mapping(bytes32=>bool) public used;
    mapping(uint256=>mapping(uint256=>uint256)) public daily;
    event Nominated(uint256 indexed keeper,bytes32 indexed pact,address indexed owner,address payee,uint256 nonce);
    event Cancelled(uint256 indexed keeper,uint256 nonce);
    event Permission(bytes32 indexed slot,address worker,uint256 until);
    event Delivered(bytes32 indexed terms,uint256 indexed keeper,uint256 version,address owner,address worker,uint8 service,bytes32 inputHash,bytes32 outputHash,bytes output);
    error Forbidden();error Invalid();error Quota();
    constructor(address nft){if(block.chainid!=1||nft.code.length==0)revert Invalid();world=IWorkKeepers(nft);}
    function nomination(address market,Pact calldata p) public view returns(bytes32 k,bytes32 digest){
        k=Terms.id(address(world),address(this),market,p);
        digest=Auth.typed(keccak256(abi.encode(keccak256("Nominate(bytes32 pact)"),k)));
    }
    function nominate(address market,Pact calldata p,bytes calldata sig) external {
        (bytes32 k,bytes32 d)=nomination(market,p);
        if(p.keeper<1||p.keeper>5000||market==address(0)||p.payee==address(0)||p.fee<10000||p.fee>1e6||
           p.until<=block.timestamp||p.until>block.timestamp+1 days||p.nonce!=sequence[p.keeper]+1)revert Invalid();
        if(world.ownerOf(p.keeper)!=p.owner||p.version!=world.holderVersion(p.keeper)||!Auth.authorized(p.owner,d,sig))revert Forbidden();
        sequence[p.keeper]=p.nonce;active[p.keeper]=k;
        emit Nominated(p.keeper,k,p.owner,p.payee,p.nonce);
    }
    function cancel(uint256 keeper)external{
        if(world.ownerOf(keeper)!=msg.sender)revert Forbidden();
        if(keeper==0||keeper>5000)revert Invalid();
        _invalidateWorkers(uint16(keeper));
        delete active[keeper];emit Cancelled(keeper,++sequence[keeper]);
    }
    function slot(uint256 id,bytes32 terms) public pure returns(bytes32){return keccak256(abi.encode(id,terms));}
    function allow(uint256 id,bytes32 terms,bytes32 inputHash,address worker,uint256 until) external {
        if(id==0||id>5000)revert Invalid();
        bytes32 k=slot(id,terms);
        if(world.ownerOf(id)!=msg.sender||worker==address(0)||terms==0||inputHash==0||used[k]||
            until<=block.timestamp||until>block.timestamp+1 hours)revert Forbidden();
        grants[k]=Grant(worker,until,world.holderVersion(id),inputHash);
        _bindWork(uint16(id),terms,inputHash,worker,until);
        emit Permission(k,worker,until);
    }
    function revoke(uint256 id,bytes32 terms) external {
        if(world.ownerOf(id)!=msg.sender)revert Forbidden();
        if(id==0||id>5000)revert Invalid();
        _unbindWork(uint16(id),terms);
        delete grants[slot(id,terms)];emit Permission(slot(id,terms),address(0),0);
    }
    function perform(bytes32 terms,uint256 id,uint256 version,uint8 service,bytes calldata input) external returns(bytes memory out){
        if(terms==0||id<1||id>5000||service!=(id-1)%8||input.length==0||input.length>1088)revert Invalid();
        bytes32 k=slot(id,terms); bytes32 ih=keccak256(input);
        if(used[k]||world.holderVersion(id)!=version)revert Forbidden();
        address owner=world.ownerOf(id);
        if(msg.sender!=owner){
            Grant memory g=grants[k];
            if(g.worker!=msg.sender||version!=g.version||g.until<block.timestamp||ih!=g.data)revert Forbidden();
            if(++daily[id][block.timestamp/1 days]>8)revert Quota();
        }
        _guardWork(uint16(id),terms,version,service,input);
        used[k]=true; delete grants[k];
        out=_work(service,input);
        emit Delivered(terms,id,version,owner,msg.sender,service,ih,keccak256(out),out);
    }
}
