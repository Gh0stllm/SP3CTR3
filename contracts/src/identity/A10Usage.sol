// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import {AtlasCommit} from "./AtlasCommit.sol";

interface IActivityHost {
    function holderVersion(uint256) external view returns(uint256);
    function usesA10Layout(uint16 id) external view returns(bool);
    function brainKey(uint256 id) external view returns(bytes32);
    function usageChanged() external;
}

/// Route receipts are attested by the sole designated signer. No EVM can prove the occurrence
/// of an external read-only call from its own state. The chain independently aggregates
/// the signed route bytes and attributes them through the pinned executable page contribution table.
contract A10Usage {
    bytes32 public constant TABLE=AtlasCommit.TABLE;
    IActivityHost public immutable host;
    address public immutable one;
    address public immutable two;
    address public immutable three;
    address[5] public pages;
    uint64 public epoch;
    uint64 public positions;
    uint64 public heads;
    uint64 public sessions;
    bytes32 public tip;
    uint256[256] private totals;
    mapping(uint256=>uint64) public personal;
    mapping(uint256=>uint64) public conversations;
    mapping(bytes32=>bool) public seenTrace;
    mapping(bytes32=>bool) public seenPrompt;
    mapping(uint256=>uint8) public creditedToday;
    struct Turn {
        uint16 keeper;uint64 version;uint48 at;uint16 positions;uint16 heads;
        bytes32 prompt;bytes32 trace;
    }
    bytes32 constant DOMAIN=keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract,bytes32 salt)");
    bytes32 constant BATCH=keccak256("Batch(address host,bytes32 layout,uint64 seq,bytes32 prior,uint48 deadline,bytes32 turnsHash,bytes32 routesHash,bytes32 selectionsHash)");
    error Config();
    error StaleBatch();
    error InvalidWitness();
    error InvalidTurn();
    error Duplicate();
    error InvalidRoute();
    error RateLimit();
    event Installed(bytes32 indexed layout);
    event Credited(uint16 indexed keeper,uint64 indexed version,bytes32 indexed trace,uint16 positions,uint16 heads);
    event Settled(uint64 indexed seq,bytes32 indexed commitment,uint64 positions,uint64 heads,uint64 sessions,address a,address b);
    constructor(address[3] memory w){
        if(w[0]==address(0)||w[0]!=w[1]||w[1]!=w[2])revert Config();
        (one,two,three)=(w[0],w[1],w[2]);host=IActivityHost(msg.sender);
    }
    function install(address[5] calldata p) external {
        if(pages[0]!=address(0))revert Config();
        bytes32[5] memory h;
        for(uint i;i<5;i++){
            if(p[i].code.length!=20001)revert Config();
            h[i]=p[i].codehash;
        }
        if(keccak256(abi.encode(h))!=AtlasCommit.TABLE)revert Config();
        pages=p;emit Installed(AtlasCommit.LAYOUT);
    }
    function digest(uint64 seq,bytes32 prior,uint48 deadline,Turn[] calldata turns,bytes calldata routes) public view returns(bytes32){
        bytes32 domain=keccak256(abi.encode(DOMAIN,keccak256("A10 Activity"),keccak256("4"),block.chainid,address(this),TABLE));
        if(turns.length>32)revert InvalidTurn();
        bytes32[] memory selections=new bytes32[](turns.length);
        for(uint i;i<turns.length;++i)selections[i]=host.brainKey(turns[i].keeper);
        bytes32 body=keccak256(abi.encode(BATCH,host,AtlasCommit.LAYOUT,seq,prior,deadline,
            keccak256(abi.encode(turns)),keccak256(routes),keccak256(abi.encode(selections))));
        return keccak256(abi.encodePacked(hex"1901",domain,body));
    }
    function _signer(bytes32 h,bytes calldata sig) private view returns(address a){
        if(sig.length!=65)revert InvalidWitness();
        bytes32 s=bytes32(sig[32:64]);
        if(uint(s)>0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0)revert InvalidWitness();
        a=ecrecover(h,uint8(sig[64]),bytes32(sig[:32]),s);
        if(a!=one)revert InvalidWitness();
    }
    function _credit(Turn calldata t) private {
        if(t.keeper==0||t.keeper>5000||!host.usesA10Layout(t.keeper)||t.version==0||t.version!=host.holderVersion(t.keeper)
        ||t.at>block.timestamp||uint(t.at)+900<block.timestamp||t.heads==0||t.heads>t.positions
        ||t.positions>512||t.prompt==0||t.trace==0)revert InvalidTurn();
        // Credit limits affect the activity ledger only. They never gate ordinary chat.
        uint dayKey=(uint(t.at)/1 days)*8192+t.keeper;
        bytes32 key=keccak256(abi.encode(dayKey,t.prompt));
        if(seenPrompt[key]||seenTrace[t.trace])revert Duplicate();
        if(creditedToday[dayKey]>=64)revert RateLimit();
        seenPrompt[key]=true;seenTrace[t.trace]=true;
        creditedToday[dayKey]++;personal[t.keeper]+=t.positions;conversations[t.keeper]++;
        emit Credited(t.keeper,t.version,t.trace,t.positions,t.heads);
    }
    function submit(uint64 seq,bytes32 prior,uint48 deadline,Turn[] calldata turns,bytes calldata routes,bytes calldata sigA,bytes calldata sigB) external {
        if(pages[0]==address(0))revert Config();
        if(seq!=epoch+1||prior!=tip||deadline<block.timestamp||deadline>block.timestamp+900)revert StaleBatch();
        if(turns.length==0||turns.length>32||routes.length>8192)revert InvalidTurn();
        bytes32 h=digest(seq,prior,deadline,turns,routes);
        // sigB stays in the ABI but must be empty. Settled records one signer.
        if(sigB.length!=0)revert InvalidWitness();
        address a=_signer(h,sigA);
        uint64 n;uint64 d;
        for(uint i;i<turns.length;i++){
            Turn calldata t=turns[i];_credit(t);n+=t.positions;d+=t.heads;
        }
        if(n>1024||uint(n)*7+d!=routes.length)revert InvalidRoute();
        // Each fresh prefill position has 7 selections. Decode positions have 8.
        // Each byte is the selected local expert in the positional layer.
        uint256[256] memory counts;
        uint at;
        for(uint i;i<turns.length;i++){
            Turn calldata t=turns[i];
            uint prompt=t.positions-t.heads;
            for(uint j;j<t.positions;){
                uint stop=j<prompt?7:8;
                for(uint l;l<stop;){
                    uint k=uint8(routes[at]);
                    if(k>=128)revert InvalidRoute();
                    unchecked {
                        counts[(l<<5)+(k>>2)]+=uint(1)<<((k&3)*64);
                        ++at;++l;
                    }
                }
                unchecked{++j;}
            }
        }
        positions+=n;heads+=d;sessions+=uint64(turns.length);
        // One increment per lane per position at most. Reserve room for the sum
        // of eight selections, a shared use and one personal position per input.
        if(positions>type(uint64).max/10)revert InvalidRoute();
        for(uint w;w<256;w++)if(counts[w]!=0)totals[w]+=counts[w];
        epoch=seq;tip=h;
        emit Settled(seq,h,n,d,uint64(turns.length),a,address(0));
        host.usageChanged();
    }
    function counter(uint256 lane) public view returns(uint64){
        if(lane>=1024)revert InvalidRoute();
        return uint64(totals[lane>>2]>>((lane&3)*64));
    }
    // Physical records: uint8 flags, uint8 encoding=1, uint16 count and up to eight uint16
    // expert IDs, read from the low end of the packed field. Count preserves expert 0.
    // 1 shared, 2 working driver, 4 expert, 8 recovery, 16 tokenizer, 32 source, 64 historical driver.
    function contribution(uint256 id) public view returns(uint8 flags,uint8 encoding,uint16 count,uint128 packed){
        if(id==0||id>5000)revert Config();
        address p=pages[(id-1)/1000];if(p==address(0))revert Config();
        uint start=1+((id-1)%1000)*20;
        uint record;
        assembly ("memory-safe") {extcodecopy(p,0,start,20) record:=shr(96,mload(0))}
        return (uint8(record>>152),uint8(record>>144),uint16(record>>128),uint128(record));
    }
    function activations(uint256 id) public view returns(uint64 value){
        if(id==0||id>5000)revert Config();
        if(epoch==0)return 0;
        (uint8 flags,uint8 encoding,uint16 count,uint128 packed)=contribution(id);
        if(encoding!=1||count>8)revert Config();
        // Shared runtime and the active driver earn one unit per fresh position.
        // Tokenizer, source, recovery and archived-driver bytes add no units.
        // Each distinct expert whose primary weights this ID stored contributes
        // once for each selection attested by the designated signer.
        if(flags&3!=0)value=positions;
        for(uint i;i<count;i++){
            value+=counter(uint16(packed));
            packed>>=16;
        }
    }
}
