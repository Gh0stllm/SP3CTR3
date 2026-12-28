// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// Test feed for isolated chains only. No live oracle is configured.
contract LocalFeed {
    int256 public price = 2000e8;
    uint256 public lag;
    uint8 public mode;
    function configure(int256 p, uint256 old, uint8 m) external {price=p;lag=old;mode=m;}
    function decimals() external view returns(uint8){return mode==2 ? 18 : 8;}
    function latestRoundData() external view returns(uint80,int256,uint256,uint256,uint80){
        require(mode!=1);
        uint256 stamp=mode==3 ? block.timestamp+30 : block.timestamp-lag;
        return (2,price,stamp,stamp,mode==4?1:2);
    }
}
contract RejectingFund {receive() external payable {revert();}}
