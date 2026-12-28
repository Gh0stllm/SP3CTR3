// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import "./KeeperRegistry.sol";

/// Pure metadata assembly. The art returned by the separate archive contains no remote URLs.
contract Label is KeeperRegistry {
    function stringOf(uint256 n) internal pure returns(string memory){
        if(n==0)return "0";
        uint256 a=n;uint256 l;
        while(a>0){a/=10;l++;}
        bytes memory out=new bytes(l);
        while(n>0){out[--l]=bytes1(uint8(48+n%10));n/=10;}
        return string(out);
    }
    function base(bytes memory b) internal pure returns(string memory){
        bytes memory chars="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        uint256 n=b.length;
        bytes memory d=new bytes((n+2)/3*4);
        assembly ("memory-safe"){
            let dst:=add(d,32)
            let start:=add(b,32)
            let tab:=add(chars,1)
            for {let i:=0} lt(i,n) {i:=add(i,3)}{
                let x:=mload(add(start,i))
                mstore8(dst,mload(add(tab,and(shr(250,x),63))))
                mstore8(add(dst,1),mload(add(tab,and(shr(244,x),63))))
                mstore8(add(dst,2),mload(add(tab,and(shr(238,x),63))))
                mstore8(add(dst,3),mload(add(tab,and(shr(232,x),63))))
                dst:=add(dst,4)
            }
            switch mod(n,3)
            case 1 {mstore8(sub(dst,2),61) mstore8(sub(dst,1),61)}
            case 2 {mstore8(sub(dst,1),61)}
        }
        return string(d);
    }
    function _trait(string memory k,string memory v) private pure returns(bytes memory){
        return abi.encodePacked('{"trait_type":"',k,'","value":"',v,'"}');
    }
    function uri(uint256 id,string calldata svg,uint256[15] calldata record) external pure returns(string memory){
        (string memory n,string memory r,string memory t,string memory v,string memory p)=profile(id);
        bytes memory attributes=abi.encodePacked(_trait("Profession",r),',',_trait("Temperament",t),',',_trait("Value",v),',',_trait("Companion",p));
        string[15] memory keys=["Days lived","Shard activations","Studies","Creations","Visits","Dreams","Energy","Confidence","Warmth","Activity","Neighbour","Conversation positions","Conversations","Experience","Voice"];
        string[5] memory activities=["Studying","Crafting","Visiting","Dreaming","Awake"];
        string[5] memory tones=["Original","Inquisitive","Methodical","Companionable","Reflective"];
        for(uint256 i;i<15;i++) {
            if(i==14)attributes=abi.encodePacked(attributes,',',_trait(keys[i],tones[record[i]]));
            else if(i==9)attributes=abi.encodePacked(attributes,',',_trait(keys[i],activities[record[i]]));
            else attributes=abi.encodePacked(attributes,',{"trait_type":"',keys[i],'","value":',stringOf(record[i]),'}');
        }
        bytes memory meta=abi.encodePacked('{"name":"',n,' #',stringOf(id),'","description":"SP3CTR3 Keeper. Public memories follow this shard across holders.","attributes":[',attributes,'],"image":"data:image/svg+xml;base64,',base(bytes(svg)),'"}');
        return string.concat("data:application/json;base64,",base(meta));
    }
    /// A 9x9 symmetrical tile with 45 cells of entropy. Each bit lights a pair or a central point.
    function tile(bytes32 mark) public pure returns(string memory){
        require(mark!=0);
        string[8] memory color=["#d6a1ff","#93efc8","#ffa35c","#ffb4df","#c2ef76","#86c8ff","#c8cdff","#88e9e1"];
        string memory path;
        for(uint256 y;y<9;y++)for(uint256 x;x<9;x++){
            if((uint256(mark)>>(5*y+(x<=4?x:8-x)))&1==1)
                path=string.concat(path,"M",stringOf(x+1)," ",stringOf(y+1),"h1v1h-1z");
        }
        return string.concat('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 11 11" shape-rendering="crispEdges"><rect width="11" height="11" fill="#100d22"/><path fill="',color[uint8(mark[0])%8],'" d="',path,'"/></svg>');
    }
    // The public journal appears as seven miniature pixel icons. Empty days stay dark.
    function _dayIcon(uint256 a) private pure returns(string memory){
        if(a==1) return '<path fill="#46a6a2" d="M0 2H5V3H8V2H13V12H8V13H5V12H0Z"/><path fill="#a0ffdf" d="M1 1H5V2H6V11H5V10H1ZM12 1H8V2H7V11H8V10H12Z"/><path fill="#458c9a" d="M2 4H5V5H2ZM8 4H11V5H8ZM2 6H5V7H2ZM8 6H11V7H8Z"/>';
        if(a==2) return '<path fill="#d6783d" d="M4 1H9V3H11V5H13V9H11V11H9V13H4V11H2V9H0V5H2V3H4Z"/><path fill="#ffda74" d="M5 0H8V2H10V4H12V8H10V10H8V12H5V10H3V8H1V4H3V2H5Z"/><path fill="#a65360" d="M5 3H8V5H10V7H8V9H5V7H3V5H5Z"/><path fill="#fff4c5" d="M6 4H7V8H6ZM5 5H8V7H5Z"/>';
        if(a==3) return '<path fill="#c74878" d="M2 1H5V2H6V3H7V2H8V1H11V2H12V3H13V7H12V8H11V9H10V10H9V11H8V12H7V13H6V12H5V11H4V10H3V9H2V8H1V7H0V3H1V2H2Z"/><path fill="#ff99b5" d="M2 2H5V3H6V4H7V3H8V2H11V3H12V6H11V7H10V8H9V9H8V10H7V11H6V10H5V9H4V8H3V7H2V6H1V3H2Z"/><path fill="#fff4df" d="M2 3H4V5H2Z"/>';
        if(a==4) return '<path fill="#9183e4" d="M4 0H7V2H5V6H6V8H8V9H11V8H13V10H11V12H9V13H4V12H2V10H1V9H0V4H1V2H2V1H4Z"/><path fill="#ded2ff" d="M4 0H7V1H5V2H4V7H5V8H6V9H8V10H11V11H5V10H3V9H2V7H1V4H2V2H4Z"/><path fill="#ffdf92" d="M10 1H11V6H10ZM8 3H13V4H8Z"/>';
        return '<path fill="#554060" d="M5 5H8V8H5Z"/>';
    }
    function _rail(uint256 x,uint256 n,string memory color) private pure returns(string memory){
        string memory s=string.concat('<g transform="translate(',stringOf(x),' 0)"><path fill="#75526e" d="M0 4H1V251H0Z"/><path fill="#f5cb86" d="M0 2H1V12H0ZM-4 6H5V7H-4ZM0 244H1V254H0ZM-4 248H5V249H-4Z"/>');
        for(uint256 j;j<10;j++){
            s=string.concat(s,'<g transform="translate(0 ',stringOf(231-j*23),')"><path fill="#543954" d="M-1-8H2V-4H4V-2H6V3H4V5H2V9H-1V5H-3V3H-5V-2H-3V-4H-1Z"/><path fill="',j<n?color:'#1d162b','" d="M0-6H1V-3H3V-1H5V2H3V4H1V7H0V4H-2V2H-4V-1H-2V-3H0Z"/>',j<n?'<path fill="#fff6dd" d="M0-2H1V3H0ZM-1 0H2V1H-1Z"/>':'','</g>');
        }
        return string.concat(s,'</g>');
    }
    function decorate(string calldata svg,uint256 day,uint256 story,uint256 visits,uint256 works,bytes32 mark) external pure returns(string memory){
        string memory rail=string.concat(_rail(10,visits,"#f880ac"),_rail(269,works,"#ffbb55"));
        string memory band='<path fill="#65466e" d="M7 255H273V256H7ZM7 278H273V279H7Z"/>';
        for(uint256 j;j<7;j++){
            uint256 key=(story>>(3*(6-j)))&7;
            band=string.concat(band,'<g transform="translate(',stringOf(68+j*24),' 267)"><path fill="',j==6&&day>0?'#f0c17c':'#4f365b','" d="M-7-10H7V-8H10V8H7V10H-7V8H-10V-8H-7Z"/><path fill="#190f29" d="M-6-9H6V-7H9V7H6V9H-6V7H-9V-7H-6Z"/><g transform="translate(-6 -6)">',_dayIcon(key),'</g>',
                j==6&&day>0?'<path fill="#ffe8a2" d="M6-11H7V-5H6ZM4-9H9V-8H4Z"><animate attributeName="opacity" values="1;.2;1" dur="2.2s" repeatCount="indefinite"/></path>':'','</g>');
        }
        band=string.concat(band,'<text x="30" y="270" font-family="monospace" font-weight="bold" font-size="',day>9999?'6':'8','" text-anchor="middle" fill="#f4cc8d">D ',stringOf(day),'</text><path fill="#996c7d" d="M49 262H50V273H49ZM230 262H231V273H230Z"/>');
        if(mark!=bytes32(0))band=string.concat(band,'<svg x="241" y="257" width="20" height="20" viewBox="0 0 11 11">',tile(mark),'</svg>');
        else band=string.concat(band,'<path fill="#755675" d="M250 261H251V274H250ZM245 267H256V268H245Z"/>');
        return string.concat('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 280 280" width="100%" height="100%"><title>Day ',stringOf(day),' / ',stringOf(visits),' visits / ',stringOf(works),' tiles</title><rect width="280" height="280" fill="#100c1d"/><svg x="12" width="256" height="256" viewBox="0 0 256 256">',svg,'</svg><g shape-rendering="crispEdges">',rail,band,'</g></svg>');
    }
}

