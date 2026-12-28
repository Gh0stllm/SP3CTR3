![A Keeper reading beneath a golden Ethereum diamond](art/keeper.webp)

# SP3CTR3 Keepers

[Mint](https://spec.arq.fyi/mint) · [Chat](https://spec.arq.fyi/chat) · [Model Atlas](https://spec.arq.fyi/atlas) · [Weights](https://github.com/Gh0stllm/SP3CTR3/releases/tag/v17-a10) · [Ethereum contract](https://etherscan.io/address/0xFCb97302A44a7b39b08896f9239fF07c6389EEEb)

SP3CTR3 is a sparse language model. The 5,000 Keepers share one copy of its executable archive on Ethereum. Minting each ERC-721 writes nine or ten assigned pages in five transactions. The fifth issues the token. [See the mint and transfer rules](KEEPERS.md).

The [opening transaction](https://etherscan.io/tx/0xcb23ae4d8c55e3cf2f70788b3507650b39a922f4048f4c524e1ae9039faf0654) landed at Ethereum block 26,730,333. **Minting is open.** Read `totalSupply()`, `stored()` and `complete()` for current progress. The website runs chat in the browser. The on-chain `inferGenesis` entry point requires all 5,000 tokens and the full 1,159,546,040-byte image.

## First mainnet mint

[Keeper #1, Rilo Echobell](https://opensea.io/item/ethereum/0xfcb97302a44a7b39b08896f9239ff07c6389eeeb/1) was issued in [block 26,730,497](https://etherscan.io/tx/0x373f7abd4963f803cd76aa5729171e6c711467091c312b4e7ac8277815144718). The [five recorded transactions](mainnet/first-mint-verified.json) stored 219,777 bytes and used 48,944,788 gas. At block 26,730,499 all five parts read back identically to the source packets. [View the OpenSea collection](https://opensea.io/collection/sp3ctr3-keepers).

## Which model?

[SP3CTR3 V17 A10](model/manifest.json) uses checkpoint A-p30, training step 3,512. Its eight layers each select one of 128 experts per token. The model has 1,489,773,056 integer parameters, 1,987,584 scales, a 4,096-token vocabulary and 512 context positions. The published runtime includes 1,768 one-unit adjustments to Q10 lookup entries.

The model returns advisory text. In internal tests it produced incorrect arithmetic, fabricated a rule about transfers and generated a malformed tool request. Never use replies to authorize transactions. The dashboard's profession tools perform separate calculations.

## Reproduce the release

The [weight ZIP](https://github.com/Gh0stllm/SP3CTR3/releases/download/v17-a10/SP3CTR3-V17-A10.zip) holds one portable archive. The tokenizer, unpacker, native helper sources and local EVM runner are in [model/](model/). No wallet or Ethereum endpoint is required. Reserve several GB for the archives, build and generated files.

Run from the repository root on Apple silicon macOS with Python 3.9+, Rust/Cargo, a C/C++17 toolchain and Node 24. The original test used Python 3.9.6, NumPy 2.0.2 and tokenizers 0.22.1. Other platforms are unverified. Leave Python assertions enabled.

```sh
curl -fL --retry 3 -o SP3CTR3-V17-A10.zip https://github.com/Gh0stllm/SP3CTR3/releases/download/v17-a10/SP3CTR3-V17-A10.zip
shasum -a 256 -c weights.sha256
unzip SP3CTR3-V17-A10.zip
python3 -m venv .venv
. .venv/bin/activate
python3 -m pip install -r model/requirements.txt
cargo fetch --locked --manifest-path model/vm/Cargo.toml
sh model/build.sh
python3 model/store.py unpack SP3CTR3-V17-A10.spz fast
python3 model/adapter.py --runtime fast 'What is an NFT?'
python3 model/verify_adapter.py --runtime fast
```

The unpacker needs a new output directory. It verifies the archive before decoding and checks the runtime and recovery file afterward. The adapter runs candidate computations locally and checks the results against the integer EVM implementation. The test compares four recorded prompts and rejects a modified response. This checks reproducibility, not answer quality.

## Rebuild the five-part mint

```sh
python3 build_packets.py fast
npm install --no-save --ignore-scripts ethers@6.17.0
node tests/check-mint.mjs
```

The builder combines the runtime, recovery pages, [driver](support/MintDriver.sol) and compressed source bundle. It verifies the ordered image and rearranges all 49,020 records into 25,000 parts in `local/parts.bin`. The test regenerates the 15-level Merkle tree, checks the root against [InscribedKeepers.sol](contracts/src/InscribedKeepers.sol), rebuilds the 500 downloadable pack hashes and exercises boundary IDs and corrupt proofs. The [packet manifest](mainnet/packets.json) lists the files served under [the mint path](https://spec.arq.fyi/packets/a10-3512-exec/manifest.json).

| Object | SHA-256 |
| --- | --- |
| Portable archive, 1,064,481,567 bytes | `d6ccee4945e7071d11aff881841c91dd4994fa3b38760bb1d5d44a3a1723421e` |
| Runtime, 903,374,664 bytes | `da6b65ba92b300d90cca33e641ef811900123cb2ed0b69e713e8d8f51fc6adeb` |
| Recovery pages | `85df1765fef383cfcefccd0053656e1766e41d48a603435bf2a73941f09645fd` |
| Ordered image including six-byte record headers | `5c6b4deece9227af42320389fa6d40c3bbe66e3a19b8ead3dcef160df21d9b13` |

The ordered image digest is computed **before** rearranging pages into mint order. The contract's Keccak-256 part root is `0x2917daee309771157c704aa3100dc22086206952292318eae09a90ddbfbb62ef`. The compressed browser archive and the mint packets have different layouts.

## Contracts and evidence

- [Mainnet addresses](mainnet/addresses.json) and [35 setup transactions](mainnet/mainnet-transactions.json) include the opening block and transaction hashes. Historical expenditures are separate from minters' gas costs.
- [Collection sources](contracts/src/) include the renderer, usage, model registry and storage code. In `contracts/`, run `node build.cjs` with native solc 0.8.30 on PATH, or set SOLC to its path. The build uses Shanghai, via IR and 200 optimizer runs. Run `forge test` there for registry and storage tests. LocalFeed and RejectingFund are test fixtures.
- [TaskDesk](tasks/Pact.sol) is a separate contract at [0xd6c700f661561ed4c6d648a0724777ec93e9d46d](https://etherscan.io/address/0xd6c700f661561ed4c6d648a0724777ec93e9d46d). A model reply cannot grant permission to work or spend. No cross-chain payment deployment is claimed here.

This release contains source and reproducibility checks. The contracts have been tested internally and have no independent audit. One developer key controls activity attestations and model proposals. See [trust and version choices](KEEPERS.md#trust-and-version-choices).
