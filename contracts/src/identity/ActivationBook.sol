// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import {A10Usage} from "./A10Usage.sol";
interface IUsagePortrait {
    function scene(uint256[11] calldata state,bytes32 mark) external view returns(string memory);
    function render(uint256 id,uint256 activations,uint256 state) external view returns(string memory);
}
abstract contract ActivationBook {
    uint256 public constant SHARDS=5000;
    bytes32 public immutable modelLayout;
    IUsagePortrait public immutable art;
    A10Usage public immutable usage;
    mapping(uint256=>uint64) internal birthUsage;
    event BatchMetadataUpdate(uint256 _fromTokenId,uint256 _toTokenId);
    error BadConfig();
    constructor(bytes32 layout,address[3] memory witnesses,IUsagePortrait painter){
        if(layout==0||address(painter).code.length==0)revert BadConfig();
        modelLayout=layout;art=painter;
        usage=new A10Usage(witnesses);
    }
    function usageChanged() external {
        if(msg.sender!=address(usage))revert BadConfig();
        emit BatchMetadataUpdate(1,SHARDS);
    }
    function epoch() public view returns(uint64){return usage.epoch();}
    function tip() public view returns(bytes32){return usage.tip();}
    function activations(uint256 id) public view returns(uint64){
        return usage.activations(id)-birthUsage[id];
    }
    function experience(uint256 id) public view returns(uint64){
        return activations(id)+usage.personal(id);
    }
}
