// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import "./ActivationBook.sol";

interface IOriginal {
    function stepFor(uint n) external pure returns(uint);
    function render(uint id,uint n,uint pose) external view returns(string memory);
}
interface IDetails {
    function profile(uint id) external pure returns(string memory,string memory,string memory,string memory,string memory);
    function tile(bytes32 mark) external pure returns(string memory);
}

/// The same read-only renderer supplies the NFT image and the interactive study.
/// All PNGs, animation instructions and symbols are read from pinned code pages.
contract Hearth is IUsagePortrait {
    address[] private plates;
    IOriginal public immutable original;
    IDetails public immutable label;
    bytes32 public immutable archive;
    uint private constant PAGE = 24575;

    constructor(IOriginal card,IDetails names,address[] memory pages,bytes32 root) {
        bytes memory hashes=new bytes(pages.length*32);
        require(pages.length>0 && pages.length<256);
        for(uint i;i<pages.length;i++){
            address p=pages[i];
            require(p.code.length>1 && (p.code.length==PAGE+1 || i+1==pages.length));
            bytes32 h=p.codehash;
            assembly ("memory-safe") { mstore(add(add(hashes,32),mul(i,32)),h) }
            plates.push(p);
        }
        require(keccak256(hashes)==root);
        archive=root;
        original=card;
        label=names;
    }
    function render(uint id,uint n,uint pose) external view returns(string memory) {
        return original.render(id,n,pose);
    }
    function get(uint i) private view returns(string memory) {
        address first=plates[0]; uint start; uint size;
        assembly ("memory-safe") {
            extcodecopy(first,0,add(1,mul(i,8)),8)
            start:=shr(224,mload(0))
            size:=and(shr(192,mload(0)),0xffffffff)
        }
        bytes memory b=new bytes(size);
        for(uint done;done<size;){
            address p=plates[start/PAGE];
            uint off=start%PAGE;
            uint len=PAGE-off;
            if(len>size-done)len=size-done;
            assembly ("memory-safe") {extcodecopy(p,add(add(32,b),done),add(off,1),len)}
            done+=len;start+=len;
        }
        return string(b);
    }
    function num(uint x) private pure returns(string memory) {
        if(x==0)return "0";
        uint v=x;uint n;
        while(v>0){v/=10;n++;}
        bytes memory out=new bytes(n);
        while(x>0){out[--n]=bytes1(uint8(48+x%10));x/=10;}
        return string(out);
    }
    function soul(uint id) private pure returns(uint t,uint theme) {
        uint r=(id-1)%8;
        uint slot=((id-1)/8*137+[uint(571),222,187,349,588,125,347,372][r])%625;
        theme=slot/25;t=(6*(slot%25)+7*theme+4*r+5)%25;
    }
    function actor(uint id,uint hits,uint act,bool peer) private view returns(string memory) {
        (uint t,)=soul(id);
        uint age=original.stepFor(hits)/4;
        uint i=(id-1)%8*8+age;
        string memory layer=string.concat(
            '<g class="',peer?'guest':'host',' t',num(t/5),'" data-keeper="',num(id),'" data-age="',num(age),'">',
            get(300+(peer?8:act*2)+(age>0?1:0)),
            '<defs><image id="',peer?'pBody':'sBody','" width="192" height="192" style="image-rendering:pixelated" href="data:image/png;base64,',get(344+i*5+t%5),get(i),'"/></defs>'
        );
        return string.concat(layer,'<g>',get(320+(peer?2:0)+(age>0?1:0)),
            '</g>',get(64+i),get(128+i),get(192+t),'</g></g></g></g></g></g></g>');
    }
    // Seven glass inlays on the front of the desk, oldest at the left.
    function inlay(uint story,uint visits,uint works) private pure returns(string memory) {
        string memory s='<g id="memories">';
        string[5] memory colors=['36233c','46a6a2','d6783d','c74878','9183e4'];
        for(uint i;i<7;i++){
            s=string.concat(s,'<g class="mark" transform="translate(',num(97+i*10),' 232)"><path fill="#',colors[story>>((6-i)*3)&7],'" d="M0 0h2v1h1v2H2v1H0V3h-1V1h1Z"/></g>');
        }
        for(uint i;i<10;i++){
            if(i<visits)s=string.concat(s,'<rect x="',num(30+5*i),'" y="233" width="2" height="2" fill="#f880ac"/>');
            if(i<works)s=string.concat(s,'<rect x="',num(224-5*i),'" y="233" width="2" height="2" fill="#ffbb55"/>');
        }
        return string.concat(s,'</g>');
    }
    // A moving spark marks progress between the eight original age thresholds.
    function sparks(uint xp) private pure returns(string memory) {
        if(xp==0)return "";
        uint n=1+(xp%47);
        return string.concat('<g id="experience" shape-rendering="crispEdges"><path fill="#3c2947" d="M104 237h48v1h-48z"/><rect x="104" y="237" height="1" fill="#e7b364" width="',num(n),'"/><rect x="',num(103+n),'" y="236" width="2" height="2" fill="#fff1b3"><animate attributeName="opacity" values="1;.35;1" dur="2.4s" repeatCount="indefinite"/></rect></g>');
    }
    function pet(uint id,uint act) private view returns(string memory) {
        (,uint theme)=soul(id);
        return string.concat(get(324+act),get(217+theme),'</g></g></g>');
    }
    /// Inputs are read from Keepers. The public scene function alone cannot attest state.
    function scene(uint[11] calldata s,bytes32 mark) external view returns(string memory) {
        uint act=s[3]==4?0:s[3];
        require(act<4 && s[0]>0 && s[0]<=5000);
        (string memory name,string memory job,,,)=label.profile(s[0]);
        string memory header=string.concat('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="100%" height="100%" data-life="',num(act),'" data-uses="',num(s[1]),'" data-day="',num(s[2]),'" data-energy="',num(s[4]),'"><title>',name,' / ',job,' / day ',num(s[2]),'</title>',get(242),
            '<defs><g id="lifeTile"><svg width="11" height="11">',mark==0?get(243):label.tile(mark),'</svg></g></defs>');
        string memory room=string.concat(get(244+(act==0?(s[2]+1)%2:act==3?2:1)),get(247+act),
            '<g data-garden="',num(s[10]),'" color="',get(336+(s[0]+s[10]/7)%8),'">',get(328+(s[10]<7?s[10]:7)),'</g>',
            '<g clip-path="url(#desk)">',actor(s[0],s[1],act,false),act==2?actor(s[5],s[6],2,true):'','</g>');
        string memory front=string.concat(get(251+act),mark==0?'':get(255),get(256+8*act+(s[0]-1)%8),pet(s[0],act),get(288+act),inlay(s[9],s[7],s[8]));
        uint chars=bytes(name).length+bytes(job).length+bytes(num(s[0])).length+7;
        return string.concat(header,room,front,sparks(s[1]),'<text x="128" y="250" text-anchor="middle" fill="#ffe4b5" font-family="Menlo,Consolas,monospace" font-weight="bold" font-size="7.5" letter-spacing=".55" lengthAdjust="spacingAndGlyphs" textLength="',num(chars*5>202?202:chars*5),'">',name,' &#183; ',job,' &#183; #',num(s[0]),'</text></svg>');
    }
}
