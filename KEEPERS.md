# How a Keeper works

**SP3CTR3 Keepers (KEEP)** is an Ethereum mainnet ERC-721 collection. IDs run from 1 to 5,000. The contract address is [0xFCb97302A44a7b39b08896f9239fF07c6389EEEb](https://etherscan.io/address/0xFCb97302A44a7b39b08896f9239fF07c6389EEEb).

## Five confirmed transactions

On [Mint](https://spec.arq.fyi/mint), choose an available ID, review the gas estimate for all five parts and verify chain ID 1 and the contract address in your wallet. Never send ETH directly to the collection.

1. The first successful part stores pages and reserves the ID for the sender.
2. Parts two through four append data in order. Each accepted part renews the seven-day window. Resume with the same wallet and check `progress(id)` if interrupted.
3. The fifth part stores the last pages and issues the NFT. A wallet batch can still fail partway. Check receipts and `ownerOf(id)` before assuming completion.

An expired reservation can still be continued by its claimant until another address begins at part zero. A restart removes the previous page references from the allocation. Gas already paid is non-refundable.

The mint price is **0 ETH plus gas**. An optional contribution, off by default, is available only on the final part. Its amount must equal the contract's fresh USD 1 quote in wei. It goes to the developer and confers no extra rights. The gas-only path skips the price feed.

[Local measurements](tests/gas-units.json) for the five gas-only steps range from 38,327,703 to 54,274,657 gas per completed Keeper. These are simulated units in ID and step order, not live fee quotes. Actual totals depend on execution state, wallet overhead and network prices. Multiply each receipt's gas used by its effective gas price and add all five.

## Inspect Keeper 13

[Briar Frostling](https://spec.arq.fyi/dashboard/13) is an Alchemist with a Snow Stoat. Her five parts are indexed 60 through 64 because the global index is `5 × (id − 1) + part`, with part numbered from 0 to 4.

| Transaction | Pages | Bytes with headers |
| --- | --- | ---: |
| 1 | 12, 5012 | 48,989 |
| 2 | 10012, 15012 | 48,390 |
| 3 | 20012, 25012 | 48,206 |
| 4 | 30012, 35012 | 48,391 |
| 5 | 38620, 43620 | 49,164 |

Total **243,140 bytes**. The first four writes alone never issue a token. See [allocation and readPart](contracts/src/InscribedKeepers.sol). Each page is encoded as a big-endian uint32 index and uint16 length followed by the page code. Every part includes a positional proof against the fixed root. The contract checks page order, sizes and deployed code hashes. After a part lands, call `readPart(k)` to recover its bytes or inspect the code at `pages(index)`. The read reverts for missing pages.

The total supply and stored-byte gates both have to pass for `inferGenesis`. This read-only function dispatches to page 49014. A successful inscription proves storage. It makes no claim about where a particular chat reply ran.

## Daily life and ownership

There are 625 Keepers in each of eight professions. Mathematicians, Philosophers, Archivists, Linguists, Alchemists, Architects, Oracles and Navigators have distinct tools. The browser's rule-based guides are separate from A10 chat.

[Keepers.sol](contracts/src/identity/Keepers.sol) implements studying, crafting, visiting and dreaming. Days are counted in 24-hour periods from birth. Anyone can call `heartbeat(ids, limit)` for overdue days. The maximum is 14 days per Keeper and 112 ID-days per call. Gas is required. The owner can tend the garden and set a focus. Daily updates require transactions.

**Before transferring**, bring the journal current. The contract rejects stale transfers. Ownership changes reset the focus, pending hint and current holder's model preference. History, original page assignments and the genesis record remain with the token. The [renderer](contracts/src/identity/Hearth.sol) and [metadata](contracts/src/identity/Label.sol) return on-chain SVG and JSON. Marketplaces may cache earlier portraits.

## Trust and version choices

[Usage](contracts/src/identity/A10Usage.sol) credits attested routes and personal activity. Experience combines contributions since mint with personal counts. The Model Atlas shows expert assignments, including unminted IDs. Opening the browser or seeing a highlighted Keeper does not submit a receipt.

One [developer address](https://etherscan.io/address/0x8D6B11CFdF079e27C17e05Cb7Ea81235887691c6) receives gifts, attests activity and controls model proposals. The repeated slots in the deployment configuration are a single authority. The key could attest inaccurate activity or propose a malicious update. There is no key rotation path.

[KeeperModels](contracts/src/KeeperModels.sol) delays new proposals for 48 hours. Proposals expire after 14 days. Holders may follow the collection (0) or pin a published, eligible version, including genesis (1), for their ownership period. The authority can roll back the active update to genesis. No version choice overwrites the original inscription.
