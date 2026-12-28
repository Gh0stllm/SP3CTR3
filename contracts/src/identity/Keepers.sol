// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import "./ActivationBook.sol";
import "./VoiceProfile.sol";

interface ILabel {
    function decorate(string calldata svg,uint256 day,uint256 story,uint256 visits,uint256 works,bytes32 mark) external pure returns(string memory);
    function uri(uint256 id, string calldata svg, uint256[15] calldata record) external view returns(string memory);
}
interface IReceiver {
    function onERC721Received(address,address,uint256,bytes calldata) external returns(bytes4);
}

/// Abstract life engine. Only InscribedKeepers implements the collection.
/// Every action is bounded. No external action execution, tokens, approvals or spending by the mind.
abstract contract Keepers is ActivationBook, VoiceProfile {
    string public constant name = "SP3CTR3 Keepers";
    string public constant symbol = "KEEP";
    bytes32 public constant imageSHA256 = 0xda6b65ba92b300d90cca33e641ef811900123cb2ed0b69e713e8d8f51fc6adeb;
    address public immutable genesis;
    address public immutable observer;
    ILabel public immutable label;
    struct Life {
        uint40 born;
        uint32 day;
        uint32 knowledge;
        uint32 works;
        uint32 visits;
        uint32 dreams;
        uint16 peer;
        uint8 energy;
        uint8 last;
        uint8 focus;
        uint8 streak;
        uint8 confidence;
        uint8 warmth;
    }
    struct Hint { uint256 id; bytes32 context; int32[4] scores; bytes32 evidence; }
    struct Plan { bytes32 evidence; uint8 activity; bytes32 contextHash; }
    struct Memory {
        uint64 uses;
        uint32 day;
        uint16 peer;
        uint8 action;
        uint8 energy;
        uint8 reason;
        uint8 warmth;
        uint8 confidence;
        uint64 epoch;
    }
    mapping(uint256=>Life) public lives;
    mapping(uint256=>mapping(uint256=>Memory)) public journal;
    mapping(uint256=>bytes32) public history;
    mapping(uint256=>Plan) public next;
    mapping(uint256=>mapping(uint256=>uint256)) public bond;
    mapping(uint256=>uint256) public holderVersion;
    mapping(uint256=>mapping(uint256=>bytes32)) public creations;
    struct Garden {uint32 watered;uint32 lockDay;}
    mapping(uint256=>Garden) public gardens;
    event Tended(uint256 indexed id,uint256 day,uint256 total);
    uint256 public contributions;
    uint256 public totalSupply;
    mapping(uint256=>address) internal holder;
    mapping(address=>uint256) internal balance;
    mapping(uint256=>address) private delegate;
    mapping(address=>mapping(address=>bool)) public isApprovedForAll;
    event Transfer(address indexed from,address indexed to,uint256 indexed tokenId);
    event Approval(address indexed owner,address indexed approved,uint256 indexed tokenId);
    event ApprovalForAll(address indexed owner,address indexed operator,bool approved);
    event MetadataUpdate(uint256 _tokenId);
    event Suggested(uint256 indexed id,uint256 indexed day,bytes32 indexed context,int32[4] scores,bytes32 evidence);
    event Lived(uint256 indexed id,uint256 indexed day,uint8 action,uint8 reason,uint64 uses,bytes32 evidence,bytes32 head);
    event Work(uint256 indexed id,uint256 indexed serial,uint256 indexed version,address owner,bytes32 artifact);
    event Visit(uint256 indexed id,uint256 indexed peer,uint256 count);
    event Focus(uint256 indexed id,uint8 focus);
    event Constellation(uint256 indexed number,uint256 indexed keeper);
    error Denied();
    error Invalid();
    error Stale();
    error Missing();
    constructor(address mind, ILabel metadata,bytes32 layout,address[3] memory witnesses,IUsagePortrait painter)
      ActivationBook(layout,witnesses,painter) {
        require(address(metadata).code.length!=0&&mind!=address(0));
        genesis=msg.sender; observer=mind; label=metadata;
    }
    function supportsInterface(bytes4 i) external pure returns(bool) {
        return i==0x01ffc9a7 || i==0x80ac58cd || i==0x5b5e139f || i==0x49064906;
    }
    function ownerOf(uint256 id) public view returns(address) {
        address a=holder[id]; if(a==address(0)) revert Missing(); return a;
    }
    function balanceOf(address a) external view returns(uint256) { if(a==address(0)) revert Invalid(); return balance[a]; }
    function getApproved(uint256 id) external view returns(address){ownerOf(id);return delegate[id];}
    function approve(address to,uint256 id) external {
        address a=ownerOf(id);
        if(to==a || !(msg.sender==a || isApprovedForAll[a][msg.sender])) revert Denied();
        delegate[id]=to;emit Approval(a,to,id);
    }
    function setApprovalForAll(address to,bool approved) external {
        if(to==msg.sender) revert Invalid();
        isApprovedForAll[msg.sender][to]=approved;emit ApprovalForAll(msg.sender,to,approved);
    }
    function transferFrom(address from,address to,uint256 id) public {
        if(birthing)revert Denied();
        address a=ownerOf(id);
        if(a!=from || to==address(0) || !(a==msg.sender || msg.sender==delegate[id] || isApprovedForAll[a][msg.sender])) revert Denied();
        if(lives[id].day!=age(id)) revert Stale();
        delete delegate[id];
        if(a!=to) {
            balance[a]--;balance[to]++;holder[id]=to;
            holderVersion[id]++;lives[id].focus=0;delete next[id];
            emit Focus(id,0);
        }
        emit Transfer(a,to,id);
    }
    function safeTransferFrom(address from,address to,uint256 id) external {safeTransferFrom(from,to,id,"");}
    function safeTransferFrom(address from,address to,uint256 id,bytes memory data) public {
        transferFrom(from,to,id);
        if(to.code.length!=0 && IReceiver(to).onERC721Received(msg.sender,from,id,data)!=IReceiver.onERC721Received.selector) revert Invalid();
    }
    bool internal birthing;
    function birth(uint16[] calldata,address) external virtual {revert Denied();}
    function _inscribedBirth(uint16 id,address to,uint16 peer) internal {
        if(birthing||id==0||id>SHARDS||to==address(0)||holder[id]!=address(0))revert Invalid();
        birthing=true;
        if(epoch()!=0)birthUsage[id]=usage.activations(id);
        holder[id]=to;holderVersion[id]=1;balance[to]++;totalSupply++;
        Life storage s=lives[id];s.born=uint40(block.timestamp);s.peer=peer;
        s.energy=75;s.last=4;s.confidence=35;s.warmth=35;
        history[id]=keccak256(abi.encode(block.chainid,address(this),id,to,s.born,s.peer,modelLayout));
        emit Transfer(address(0),to,id);
        if(to.code.length!=0&&IReceiver(to).onERC721Received(msg.sender,address(0),id,"")!=IReceiver.onERC721Received.selector)revert Invalid();
        birthing=false;
    }
    function age(uint256 id) public view returns(uint256) {
        ownerOf(id);return (block.timestamp-lives[id].born)/1 days;
    }
    // Optional, one gift per token-day regardless of a change in owner.
    function tend(uint id) external {
        if(msg.sender!=ownerOf(id))revert Denied();
        Life storage s=lives[id];
        Garden storage g=gardens[id];
        if(s.day!=age(id)||g.lockDay>s.day)revert Stale();
        g.lockDay=s.day+1;g.watered++;
        // A change to warmth invalidates the hint's context. Let the observer refresh it.
        if(s.warmth<100 && next[id].evidence!=0)delete next[id];
        s.warmth=_plus(s.warmth,3);
        emit Tended(id,s.day,g.watered);
        emit MetadataUpdate(id);
    }
    function workCount(uint256 id) external view returns(uint256){ownerOf(id);return lives[id].works;}
    /// 0 = independent, 1 = study, 2 = craft, 3 = visit. A preference cannot spend or prevent rest.
    function setFocus(uint256 id,uint8 f) external {
        if(msg.sender!=ownerOf(id)) revert Denied();
        if(f>3)revert Invalid();
        if(lives[id].day!=age(id))revert Stale();
        lives[id].focus=f; delete next[id]; emit Focus(id,f);
    }
    function brainKey(uint256 id) public view virtual returns(bytes32);
    function context(uint256 id) public view returns(bytes32){
        ownerOf(id); Life memory s=lives[id];
        return keccak256(abi.encode(brainKey(id),id,holderVersion[id],s.day+1,s.energy,s.knowledge,s.works,s.visits,s.dreams,s.peer,s.focus,s.warmth,s.confidence));
    }
    /// The observer reports local model scores. Checking a digest is not a proof of inference.
    function suggest(Hint[] calldata h) external {
        if(msg.sender!=observer)revert Denied();
        if(h.length==0||h.length>64)revert Invalid();
        for(uint256 j;j<h.length;j++){
            Hint calldata a=h[j];
            if(a.context!=context(a.id)||a.evidence==0||(next[a.id].evidence!=0&&next[a.id].contextHash==a.context)||age(a.id)!=lives[a.id].day)revert Stale();
            uint8 choice;
            for(uint8 i=1;i<4;i++) if(a.scores[i]>a.scores[choice])choice=i;
            next[a.id]=Plan(a.evidence,choice,a.context);
            emit Suggested(a.id,lives[a.id].day+1,a.context,a.scores,a.evidence);
        }
    }
    /// Activity 0 study, 1 craft, 2 visit, 3 dream. Reason 0 need, 1 model, 2 preference, 3 routine.
    function choose(uint256 id) public view returns(uint8 action,uint8 reason) {
        ownerOf(id);
        Life memory s=lives[id];
        if(s.energy<22)return (3,0);
        // Catch-up may process days before the peer existed. Count visits only
        // when the peer was already minted at the close of this life day.
        bool peerReady=holder[s.peer]!=address(0) &&
            lives[s.peer].born<=uint256(s.born)+(uint256(s.day)+1)*1 days;
        if(s.knowledge>=s.works+2 && s.last!=1) return (1,3);
        if(peerReady&&s.day>=3 && s.visits<s.day/3 && s.last!=2)return (2,3);
        if(s.day>=2 && s.works==0)return (1,3);
        if(s.focus!=0&&(s.focus!=3||peerReady)&&(s.last!=s.focus-1||s.streak<2))return (s.focus-1,2);
        Plan memory p=next[id];
        if(p.evidence!=0&&p.contextHash==context(id)&&(p.activity!=2||peerReady)&&(s.last!=p.activity||s.streak<2))return(p.activity,1);
        (int256 warm,int256 curious,,,int256 precise,int256 sociable)=dials(id);
        uint256 seed=uint256(keccak256(abi.encode(id,s.day,s.works,s.visits,s.energy,experience(id),s.warmth,s.confidence)));
        uint256 learn=uint256(120+curious);
        uint256 build=uint256(120+precise)+s.confidence;
        uint256 meet=uint256(120+(warm+sociable)/2)+s.warmth;
        uint256 roll=seed%(learn+build+meet+25);
        action=roll<learn?0:roll<learn+build?1:roll<learn+build+meet?2:3;
        if(action==s.last&&s.streak>=2)action=(action+1)%3;
        if(action==2&&!peerReady)action=s.last==0?1:0;
        return (action,3);
    }
    function _plus(uint8 x,uint8 amount) private pure returns(uint8){return x+amount>100?100:x+amount;}
    function _live(uint256 id) private {
        (uint8 a,uint8 reason)=choose(id);
        Life memory s=lives[id];
        uint64 used=experience(id);
        bytes32 proof=reason==1?next[id].evidence:bytes32(0);
        if(next[id].evidence!=0)delete next[id];
        s.day++;
        s.streak=(s.last==a)?s.streak+1:1;
        s.last=a;
        if(a==0){
            s.energy-=15;s.knowledge++;s.confidence=_plus(s.confidence,3);
        }else if(a==1){
            s.energy-=22;s.works++;s.confidence=_plus(s.confidence,5);
            bytes32 mark=keccak256(abi.encode(history[id],id,s.day,s.works,s.knowledge,used,proof));
            creations[id][s.works]=mark;
            emit Work(id,s.works,holderVersion[id],holder[id],mark);
            contributions++;
            if(contributions%8==0)emit Constellation(contributions/8,id);
        }else if(a==2){
            s.energy-=10;s.visits++;s.warmth=_plus(s.warmth,6);
            uint256 n=++bond[id][s.peer];
            bond[s.peer][id]=n;
            emit Visit(id,s.peer,n);
        }else{
            s.energy=_plus(s.energy,42);s.dreams++;
            s.warmth=_plus(s.warmth,1);
        }
        lives[id]=s;
        Memory memory row=Memory(used,s.day,s.peer,a,s.energy,reason,s.warmth,s.confidence,epoch());
        journal[id][s.day]=row;
        bytes32 head=keccak256(abi.encode(history[id],row,proof,holderVersion[id],s.focus,tip()));
        history[id]=head;
        emit Lived(id,s.day,a,reason,used,proof,head);
    }
    /// No keeper operator privilege. Old days use the current usage snapshot at settlement time.
    function heartbeat(uint16[] calldata ids,uint256 limit) external {
        if(limit==0||limit>14||ids.length==0||ids.length*limit>112)revert Invalid();
        bool moved;
        for(uint256 i;i<ids.length;i++){
            uint256 id=ids[i];
            for(uint256 k;k<i;k++)if(ids[k]==id)revert Invalid();
            uint256 due=age(id)-lives[id].day;
            if(due==0)continue;
            if(due>limit)due=limit;
            for(uint256 j;j<due;j++)_live(id);
            emit MetadataUpdate(id);
            moved=true;
        }
        if(!moved)revert Stale();
    }
    function portrait(uint256 id) public view returns(string memory) {
        return preview(id,experience(id));
    }
    /// Counterfactual art is read-only. tokenURI always takes the counted path.
    function preview(uint256 id,uint64 uses) public view returns(string memory) {
        ownerOf(id);
        Life memory s=lives[id];
        uint256 story;
        for(uint256 i;i<7&&i<s.day;i++)story|=(uint256(journal[id][s.day-i].action)+1)<<(3*i);
        return art.scene([id,uses,s.day,s.last,s.energy,s.peer,holder[s.peer]==address(0)?uint64(0):experience(s.peer),s.visits,s.works,story,gardens[id].watered],creations[id][s.works]);
    }
    function watch(uint256 id,uint8 action) external view returns(string memory){
        if(action>3)revert Invalid();
        ownerOf(id);
        Life memory s=lives[id];
        uint256 story;
        for(uint256 i;i<7&&i<s.day;i++)story|=(uint256(journal[id][s.day-i].action)+1)<<(3*i);
        return art.scene([id,experience(id),s.day,action,s.energy,s.peer,holder[s.peer]==address(0)?uint64(0):experience(s.peer),s.visits,s.works,story,gardens[id].watered],creations[id][s.works]);
    }
    function keepsake(uint256 id,uint64 uses) external view returns(string memory){
        ownerOf(id);
        Life memory s=lives[id];
        uint256 story;
        for(uint256 i;i<7&&i<s.day;i++)story|=(uint256(journal[id][s.day-i].action)+1)<<(3*i);
        string memory original=art.render(id,uses,s.last==4?0:s.last==3?4:s.last==2?1:2);
        return label.decorate(original,s.day,story,s.visits,s.works,creations[id][s.works]);
    }
    function voice(uint256 id) public view returns(uint8){
        ownerOf(id);
        uint64 xp=experience(id);
        if(xp==0)return 0;
        Life storage l=lives[id];
        uint256 phase;
        while(xp>=8){xp/=8;++phase;}
        return uint8(1+(id+phase+l.knowledge+2*uint(l.works)+3*uint(l.visits)+l.dreams)%4);
    }
    function tokenURI(uint256 id) external view returns(string memory){
        Life memory s=lives[id];
        return label.uri(id,portrait(id),[uint256(s.day),activations(id),s.knowledge,s.works,s.visits,s.dreams,s.energy,
            s.confidence,s.warmth,s.last,s.peer,usage.personal(id),usage.conversations(id),experience(id),voice(id)]);
    }
}
