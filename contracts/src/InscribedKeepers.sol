// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import {KeeperModels} from "./KeeperModels.sol";
import {AtlasCommit} from "./identity/AtlasCommit.sol";
import {Keepers,ILabel} from "./identity/Keepers.sol";
import {IUsagePortrait} from "./identity/ActivationBook.sol";

interface IEthUsd {
    function decimals() external view returns(uint8);
    function latestRoundData() external view returns(uint80,int256,uint256,uint256,uint80);
}
/// A10 collection. Every minted ID is backed by a fixed set of inference and recovery pages.
contract InscribedKeepers is Keepers {
    KeeperModels public immutable models;
    function usesA10Layout(uint16 id) external view returns(bool) {
        return models.usesA10Layout(id);
    }
    function brainKey(uint256 id) public view override returns (bytes32 key) {
        if(id==0||id>5000)revert Invalid();
        (,,key)=models.resolve(uint16(id));
    }
    bytes32 public constant ARCHIVE_SHA256=0x5c6b4deece9227af42320389fa6d40c3bbe66e3a19b8ead3dcef160df21d9b13;
    bytes32 public constant PART_ROOT=0x2917daee309771157c704aa3100dc22086206952292318eae09a90ddbfbb62ef;
    uint256 public constant BYTES=1159546040;
    uint256 public constant PARTS=25000;
    uint256 public constant PAGE_COUNT=49020;
    uint16 public immutable edition;
    uint8 public immutable perKeeper;
    uint32 public stored;
    bool private writing;
    struct Reservation {address claimant;uint48 expires;uint8 done;}
    mapping(uint256=>Reservation) public progress;
    mapping(uint256=>address) public pages;
    event Stored(uint256 indexed id,uint256 indexed index,address indexed depositor,bytes32 digest);
    event Inscribed(uint256 indexed id,address indexed owner,bytes32 indexed genesis,bytes32 root);
    error BadPart();
    address payable public immutable treasury;
    IEthUsd public immutable feed;
    bool public mintOpen;
    uint256 public totalSupport;
    uint16 public contributors;
    event Opened(address indexed authority);
    event Supported(uint16 indexed id,address indexed payer,address indexed fund,uint256 amount);
    error SaleClosed();
    error BadContribution();
    /// One irreversible opening. No privileged close can strand a pending reservation.
    function openMint() external {
        if(msg.sender!=genesis || mintOpen || usage.pages(0)==address(0))revert Denied();
        mintOpen=true;
        emit Opened(msg.sender);
    }
    /// USD 1 in wei rounded to the nearest wei, for an 8-decimal ETH/USD feed.
    /// Invalid feeds offer no quote. The free path never queries the feed.
    function fundQuote() public view returns(address recipient,uint256 amount,uint256 updatedAt) {
        recipient=treasury;
        try feed.decimals() returns(uint8 dec){if(dec!=8)return(recipient,0,0);}
        catch{return(recipient,0,0);}
        try feed.latestRoundData() returns(uint80 round,int256 px,uint256,uint256 stamp,uint80 answered) {
            if(round==0 || answered<round || px<=0 || stamp==0 || stamp>block.timestamp ||
                block.timestamp-stamp>1 hours)return(recipient,0,0);
            amount=(1e26+uint256(px)/2)/uint256(px);
            updatedAt=stamp;
        }catch{return(recipient,0,0);}
    }
    constructor(address mind,ILabel metadata,bytes32 layout,address[3] memory witnesses,IUsagePortrait painter,uint16 count,address[3] memory council,address payable fund,IEthUsd oracle)
        Keepers(mind,metadata,layout,witnesses,painter) {
        if(layout!=AtlasCommit.LAYOUT||block.chainid!=1||count!=5000)revert Invalid();
        // Bind every privileged address, including the two legacy three-element
        // arrays, to the designated deployer. The child contracts enforce equality
        // of all array entries. No second authority or runtime key substitution.
        if(msg.sender!=0x8D6B11CFdF079e27C17e05Cb7Ea81235887691c6||mind!=msg.sender
            ||fund!=msg.sender||witnesses[0]!=msg.sender||council[0]!=msg.sender)revert Invalid();
        if(fund==address(0)||fund==address(this)||address(oracle).code.length==0)revert Invalid();
        treasury=fund;feed=oracle;
        models=new KeeperModels(address(this),council);
        edition=count;perKeeper=uint8(PARTS/count);
    }
    // No administrator, legacy ring, fee-taking or arbitrary mint route.
    function birth(uint16[] calldata,address) external pure override {revert Denied();}
    function complete() external view returns(bool){return totalSupply==edition&&stored==BYTES;}
    /// Immutable association. Model preferences, releases and ownership do not alter it.
    function genesisRecord(uint16 id) public view returns(bytes32){
        ownerOf(id);
        return keccak256(abi.encode(block.chainid,address(this),id,PART_ROOT,ARCHIVE_SHA256,imageSHA256));
    }
    /// Each ID contributes inference and recovery. Page order is independent of sale order.
    function allocation(uint16 id,uint8 part) public pure returns(uint256[3] memory keys,uint256 n){
        if(id==0||id>5000||part>=5)revert BadPart();
        uint256 i=id-1;
        if(part<3){
            uint256 a=i+uint256(part)*10000;
            return ([a,a+5000,uint256(0)],2);
        }
        if(part==3){
            keys[0]=i+30000;
            if(i<3608)keys[1]=35000+i;
            else if(i<3614)keys[1]=49014+i-3608;
            else if(i>=4594)keys[1]=48608+i-4594;
            return(keys,keys[1]==0?1:2);
        }
        return ([38608+i,43608+i,uint256(0)],2);
    }
    /// Preserve exact runtime code, including executable readers and data-page STOP bytes.
    function _store(bytes calldata data) private returns(address p){
        bytes memory init=abi.encodePacked(bytes1(0x61),uint16(data.length),hex"80600a5f395ff3",data);
        assembly ("memory-safe") {p:=create(0,add(init,32),mload(init))}
        if(p==address(0)||p.code.length!=data.length||p.codehash!=keccak256(data))revert BadPart();
    }
    function _reset(uint16 id,uint8 done) private {
        for(uint8 a;a<done;a++){
            (uint256[3] memory keys,uint256 n)=allocation(id,a);
            for(uint256 j;j<n;j++){
                stored-=uint32(pages[keys[j]].code.length+6);
                delete pages[keys[j]];
            }
        }
    }
    function inscribe(uint16 id,uint8 part,bytes calldata data,bytes32[15] calldata branch) external payable {
        if(!mintOpen) revert SaleClosed();
        if(msg.value!=0){
            if(part!=4)revert BadContribution();
            (,uint256 quote,)=fundQuote();
            if(quote!=msg.value)revert BadContribution();
        }
        if(writing||id==0||id>edition||part>=perKeeper)revert BadPart();
        Reservation storage r=progress[id];
        if(r.done==5)revert BadPart();
        if(r.done!=0&&r.claimant!=msg.sender){
            if(block.timestamp<r.expires||part!=0)revert Denied();
            _reset(id,r.done);
            r.done=0;
        }
        if(r.done!=part)revert BadPart();
        uint256 k=uint256(id-1)*5+part;
        bytes32 d=keccak256(data);
        bytes32 h=keccak256(abi.encodePacked(uint32(k),d));
        for(uint256 m;m<15;m++){
            h=((k>>m)&1)==0?keccak256(abi.encodePacked(h,branch[m])):keccak256(abi.encodePacked(branch[m],h));
        }
        if(h!=PART_ROOT)revert BadPart();
        writing=true;
        (uint256[3] memory keys,uint256 n)=allocation(id,part);
        uint256 off;
        for(uint256 i;i<n;i++){
            uint256 key=uint32(bytes4(data[off:off+4]));
            uint256 size=uint16(bytes2(data[off+4:off+6]));
            if(key!=keys[i]||pages[key]!=address(0)||size==0||size>24576)revert BadPart();
            off+=6;
            pages[key]=_store(data[off:off+size]);
            off+=size;
        }
        if(off!=data.length)revert BadPart();
        r.claimant=msg.sender;r.expires=uint48(block.timestamp+7 days);r.done++;
        stored+=uint32(data.length);
        emit Stored(id,k,msg.sender,d);
        if(r.done==perKeeper){
            uint16 peer=id==13?6:id%100==0?id-99:id+1;
            _inscribedBirth(id,msg.sender,peer);
            emit Inscribed(id,msg.sender,genesisRecord(id),PART_ROOT);
            if(msg.value!=0){
                totalSupport+=msg.value;
                ++contributors;
                (bool sent,)=treasury.call{value:msg.value}("");
                if(!sent)revert BadContribution();
                emit Supported(id,msg.sender,treasury,msg.value);
            }
        }
        writing=false;
    }
    function readPart(uint256 k) external view returns(bytes memory result){
        if(k>=PARTS)revert BadPart();
        (uint256[3] memory keys,uint256 n)=allocation(uint16(1+k/5),uint8(k%5));
        for(uint256 i;i<n;i++){
            bytes memory b=pages[keys[i]].code;
            if(b.length==0)revert BadPart();
            result=abi.encodePacked(result,uint32(keys[i]),uint16(b.length),b);
        }
    }
    /// Explicit original-release inference. No writes, no authorization, no model veto.
    function inferGenesis(uint16 id,bytes calldata input) external view returns(bytes memory) {
        ownerOf(id);
        if(totalSupply!=edition||stored!=BYTES||writing)revert BadPart();
        (bool ok,bytes memory result)=pages[49014].staticcall(input);
        if(!ok||result.length==0)revert BadPart();
        return result;
    }
}
