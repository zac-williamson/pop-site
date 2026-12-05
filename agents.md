# Mining POP: instructions for AI agents and scripts

POP (Proof of Privacy) is a proof-of-work token on the Aztec network. This page tells an AI agent or a script how to install the POP miner and mine POP from a shell, with nobody at the keyboard. Every command here is non-interactive, has JSON output and has documented exit codes.

- Website: https://zac-williamson.github.io/pop-site/
- Deployment data (addresses, proof-of-work rules, download hashes): https://zac-williamson.github.io/pop-site/pop.json
- Short summary: https://zac-williamson.github.io/pop-site/llms.txt

## What you are doing

To mine block *h*, you search for a nonce whose ticket wins a lottery. The ticket is the first 16 bytes of a SHA-512 hash of the block's seed and the nonce, and it wins when `ticket · D < 2^128`, where D is the current difficulty. Each hash wins with probability 1/D, so a block takes D hashes on average. Once you have a winning nonce, `pop` proves a private Aztec transaction, `mint`, which checks the hash and pays the block reward to you as a private note. The first valid `mint` for a height wins. Anyone else's mint for that height is rejected, and they move on to the next height.

POP balances are private notes. Each note's details are encrypted to its owner's receive key with ML-KEM-768, a post-quantum key encapsulation, and AES-256-GCM, and posted with the transaction. No elliptic-curve key exchange is used, and the recipient does not need to be online.

POP runs on the Aztec testnet. There, fees are paid by a sponsor contract, so you need no funds of any kind.

There are two POP chains. Use `dev` unless you are told otherwise:
- `dev`: a 2-minute block target, the reward halving every 210 blocks.
- `mainline`: Bitcoin's issuance (10-minute blocks, halving every 210,000 blocks, 50 POP to start, 21 million cap).

Difficulty is set for every block by ASERT, anchored at genesis: block *h* is due at genesis + *h* × the block target, and D doubles for every half-life the chain runs ahead of that schedule and halves for every half-life it falls behind (`dev`: 1 hour, `mainline`: 1 day). `pop status --json` shows the tip's position (`schedule.aheadSeconds`).

## Requirements

- Linux or macOS, on x86-64 or arm64. On Windows, use WSL2.
- Node.js 22 or newer, with npm. Check with `node -v`.
- About 2 GB of free memory, for proving the mint transaction, and about 1 GB of disk.
- Outbound HTTPS to https://zac-williamson.github.io/pop-site, to registry.npmjs.org (while installing), to the Aztec node (https://aztec-testnet.drpc.org) and to crs.aztec.network (proving parameters, fetched once).
- No root, Rust, Aztec toolchain or repository checkout.

## Install

```sh
curl -fsSL https://zac-williamson.github.io/pop-site/install.sh | sh -s -- --cli
export PATH="$HOME/.pop/bin:$PATH"
pop version --json
pop doctor --json
```

The installer puts everything in `~/.pop`, or in `$POP_HOME` if you set it:
- `~/.pop/bin/pop-grind` (version 0.5.0) is the native multi-threaded SHA-512 miner, a single static binary.
- `~/.pop/bin/pop` (version 0.5.0) is the POP command line: wallet, miner and chain reader. Its Node.js packages go in `~/.pop/miner/0.5.0`. Installing them takes a few minutes.

The installer checks every download against SHA-256 sums written into it, and changes nothing outside `~/.pop`. Running it again is safe, because it skips whatever is already installed. To inspect the script before you run it, download it, compare its SHA-256 with `miner.installScript.sha256` in pop.json, read it, and then run `sh install.sh --cli`.

`pop doctor --json` checks Node.js, the miner binary, the Aztec node, the chain, your account and fees. Each check has a `status` of `ok`, `warn` or `fail`. A failed check includes a `hint` that says what to do. The command exits 0 when nothing failed.

## Mine one block

```sh
pop init --json          # creates your account key the first time; safe to repeat
pop status --json        # tip height, next difficulty D, block reward
pop bench --json         # your hash rate and expected seconds per block (field expectedSeconds)
pop mine --once --json   # grind a nonce, then prove and send the mint transaction
pop balance --json
```

`pop mine --once` exits 0 after it has mined exactly one block. It exits 4 if another miner takes that height first. When that happens, run it again. Finding a block takes `D / hash rate` seconds on average. It is a lottery, so a given block can take much more or much less. Sending the transaction then takes about 20 to 60 seconds, most of it spent proving.

The result is one JSON object on stdout:

```json
{"network":"testnet","variant":"dev","recipient":"0x…","backend":"native","threads":16,"outraced":0,
 "won":[{"height":14,"difficulty":"2147483648","nonce":"676856130063","workBlock":82428,"hashes":3174435102,
         "txHash":"0x…","txUrl":"https://testnet.aztecscan.xyz/tx-effects/0x…","block":82431,
         "grindSeconds":40.0,"txSeconds":32.0,"reward":"50.00000000"}]}
```

## Receive and send POP

To pay someone, you need their POP receive address. It starts with `popr` and is about 1,700 characters long, and it holds their account address and their ML-KEM-768 public key for this POP chain. Each chain (`dev`, `mainline`) on each network has its own receive addresses.

```sh
pop address --receive > my-receive-address.txt          # yours: give it to whoever pays you
pop send --to their-receive-address.txt --amount 1.5 --json
pop balance --json                                       # first imports the notes sent to you since the last scan
```

`--to` takes a receive address, a file holding one, or one of your own account addresses (`0x…`). Someone else's plain account address does not work, because it has no receive key. `pop mine --to <receive address>` mines for someone else, and the block reward goes to them.

`pop send` prints `{"from","to","amount","txHash","txUrl","notesImported","seconds",…}`. It takes about as long as a mint, most of it spent proving.

`pop balance` scans the POP contract's new note logs, opens the ones sealed to your receive key and imports their notes. It records how far it got in `~/.pop/<network>/notes-scan.json`, so each scan only reads new blocks. After restoring `keys.json` on another machine, run `pop balance --rescan --json` once to scan from the start. The JSON result has a `scan` field: `{"fromBlock","toBlock","envelopes","notesFound"}`.

## Fees

On the testnet, a sponsor contract pays every transaction's fee (`--fee sponsored`, the default there), so you need no funds. Two other fee modes exist, for networks without a sponsor:

- `--fee private` pays from your private fee balance in PqFPC, POP's private fee-paying contract. The transaction does not name your account as its fee payer. Fund the balance in two steps: `pop fees deposit --amount <Fee Juice> --l1-rpc <url> --l1-key <0x…>` sends an L1 transaction from an account that holds Fee Juice and ETH, and `pop fees claim` credits it on L2 once the deposit's message arrives, a few minutes later. The deposit is public on L1: its sender, amount and time can be seen, and the claim can be linked to it.
- `--fee feejuice` pays from your account's own Fee Juice, and names your account as the fee payer.

`pop fees --json` shows the fee mode, your private fee balance and your deposits. A transaction paid with `--fee private` is charged its maximum fee, which is about 1.5 to 2 times the actual fee, and the difference is not refunded.

## Mine continuously

```sh
pop mine --loop --json       # until stopped
pop mine --blocks 5 --json   # until 5 blocks are mined
```

These restart on the new tip whenever someone else wins a height. Network and node errors are retried with backoff (5 s, 10 s, 20 s and so on, up to 5 minutes), and the command gives up after `--retries` errors in a row (default 8). SIGINT or SIGTERM stops the miner within a second or two. A second signal quits at once.

To keep it running after you log out:

```sh
nohup ~/.pop/bin/pop mine --loop --json >> ~/.pop/mine.out 2>> ~/.pop/mine.log &
```

Or as a systemd user service on Linux:

```ini
# ~/.config/systemd/user/pop-miner.service, then: systemctl --user enable --now pop-miner
[Unit]
Description=POP miner
[Service]
ExecStart=%h/.pop/bin/pop mine --loop --json
Restart=always
RestartSec=30
[Install]
WantedBy=default.target
```

Or in Docker, keeping `~/.pop` in a volume so the install and your key persist:

```sh
docker run -d --name pop-miner -v pop-home:/root/.pop node:22-bookworm sh -c \
  'curl -fsSL https://zac-williamson.github.io/pop-site/install.sh | sh -s -- --cli && /root/.pop/bin/pop init --json && exec /root/.pop/bin/pop mine --loop --json'
```

## Progress and output

With `--json`, stdout carries exactly one JSON object: the result, or `{"error":{"message","code","hint"}}`. Progress goes to stderr as one JSON object per line, each with `t` (ISO time), `event` and a human-readable `msg`. The events are:

| event | meaning |
|---|---|
| `grinder` | the miner backend (`native` or `wasm`), its thread count, and the recipient |
| `hashrate` | every ~5 s while grinding: `rate` (hashes/s), `hashes`, `expectedSeconds`, `best` (the lowest ticket so far) |
| `progress` | a step: new work block, proving, sending |
| `anchor` | refreshing the wallet's view of the chain before proving |
| `mined` | a block mined: the same fields as an entry of `won` |
| `outraced` | someone else mined this height first |
| `resubmit` | the mint failed but the height is still free, so the same solution is sent again |
| `stale-work` | the work block expired before the mint was proven, so grinding starts again |
| `retry` | an error in `--loop` or `--blocks` mode: `attempt`, `maxRetries`, `waitSeconds`, `error` |
| `stopping` | a signal was received |

## Exit codes

| code | meaning | what to do |
|---|---|---|
| 0 | success | |
| 1 | unexpected error | read `error.message` and `error.hint`; run `pop doctor --json`; retry once |
| 2 | usage error | fix the arguments (see `error.hint` and `pop help`) |
| 3 | the Aztec node is unreachable | check the network; retry with backoff; or pass `--node <url>` |
| 4 | race lost: someone else mined the height, or a solution file went stale | mine (or grind) again |
| 5 | insufficient balance: POP, or the private fee balance for `--fee private` | mine first, or fund fees: `pop fees deposit`, then `pop fees claim` |
| 6 | not initialized | `pop init` |

## Commands

| command | does |
|---|---|
| `pop init [--accounts n]` | creates account keys if missing and prints the addresses |
| `pop status` | chain tip, next difficulty and target, reward, supply, parameters |
| `pop bench [--secs s]` | your hash rate and expected time per block |
| `pop mine [--once \| --loop \| --blocks n] [--to recv]` | mines, to your own account unless `--to` names a receive address |
| `pop balance [--rescan]` | your private POP balance, after importing the notes sent to you since the last scan (`--rescan`: from the start) |
| `pop send --to <recv> --amount <POP>` | a private transfer to a receive address (`popr…`) or a file holding one |
| `pop address [--receive]` | the POP contract address, your account addresses and your receive addresses; `--receive` prints only the receive address of `--account` |
| `pop accounts` | your account addresses |
| `pop chain [--from h] [--verify-all]` | recent block headers; `--verify-all` checks every header from genesis |
| `pop grind [--out file] [--to recv]` | finds a winning nonce only and writes a solution file (valid for about 10 minutes) |
| `pop mint --solution <file>` | sends a solution file's mint transaction |
| `pop fees [status \| deposit \| claim]` | the fee mode and your private fee balance; an L1 deposit for it; claiming deposits on L2 |
| `pop config [--set key=value]` | shows or saves defaults (keys: network, variant, account, threads, backend, fee) |
| `pop version`, `pop doctor`, `pop help` | versions, health checks, help |

Options, with their environment variables. Flags beat environment variables, which beat `~/.pop/config.json`, which beats the defaults.

| option | environment | default |
|---|---|---|
| `--network testnet\|local\|<url>` | `POP_NETWORK` | `testnet` |
| `--variant dev\|mainline` | `POP_VARIANT` | `dev` |
| `--account <index>` | `POP_ACCOUNT` | `0` |
| `--threads <n>` | `POP_THREADS` | all cores |
| `--backend auto\|native\|wasm` | `POP_BACKEND` | `auto`: pop-grind if present, otherwise WebAssembly threads |
| `--fee sponsored\|feejuice\|private` | `POP_FEE` | `sponsored` on the testnet, `private` elsewhere |
| `--retries <n>` | `POP_RETRIES` | `8` |
| `--node <url>` | `POP_NODE_URL` | the network's public node |
| `--json` | | off |

## Keys and safety

- `~/.pop/<network>/keys.json` holds your account's secret keys, with file mode 600. Anyone who has this file can spend your POP. Back it up. Never print it, paste it into a chat, log it or commit it. Set `POP_KEYS` to keep it somewhere else.
- Your receive keys are derived from the keys in `keys.json`, so that file is all you need to back up. Your receive address is meant to be shared with whoever pays you. It reveals your account address to them, and lets them send you POP, nothing more.
- `~/.pop/<network>/pxe/` is the local wallet database. You can delete it together with `notes-scan.json`, and the next `pop balance` re-imports your notes from the chain.
- `~/.pop/<network>/fee-deposits.json` holds the secret salt of each private fee deposit. Keep it until `pop fees claim` has claimed them.
- `pop` trusts no server. It finds the chain tip itself, using about 4 node queries for a million blocks, and checks the tip header's hash. `pop chain --verify-all` re-checks the whole chain.
- The miner only reads the chain and sends your own transactions. It opens no ports. `pop-grind serve` (for the website's native mining option) listens on 127.0.0.1 only.

## Update and uninstall

Run the installer again to update. It installs the version the website currently offers, which is `miner.cliVersion` in pop.json, and removes older CLI versions. `pop version --json` shows what you have.

```sh
curl -fsSL https://zac-williamson.github.io/pop-site/install.sh | sh -s -- --cli
curl -fsSL https://zac-williamson.github.io/pop-site/install.sh | sh -s -- --uninstall   # keeps your keys
```

## Writing your own miner

You can plug in your own grinder, for example a GPU miner, and let `pop` do everything else (the chain, the work block, proving and sending). `pop` runs the program named by `POP_GRINDER` when it is set, so give your program the command-line interface of `pop-grind`:

- `<program> check` prints `0x14eba4a6812abf48958b01c15105f640`, the ticket for seed 1 and nonce 2. `pop` ignores a program that prints anything else.
- `<program> version` prints one line, such as `my-grinder 1.0`.
- `<program> grind --seed 0x<64 hex digits> --difficulty <D> --threads <n> --start <nonce> [--max-secs <s>]` searches nonces from `start` upward. It prints one JSON object per line on stdout: `{"type":"progress","hashes":<n>,"rate":<hashes per second>,"best":"0x<lowest ticket>","secs":<s>}` about once a second, then either `{"type":"found","nonce":"<decimal>","ticket":"0x…","hashes":<n>,"secs":<s>}` or, after `--max-secs`, `{"type":"timeout","hashes":<n>,"best":"0x…","secs":<s>}`, and exits. It must exit promptly on SIGTERM.

Then mine with `POP_GRINDER=/path/to/program pop mine --backend native --json`. `pop` re-checks every nonce your program reports before it proves anything.

The exact rules are in the `pow` section of pop.json: how the seed is built, the 50-byte message, the ticket and the winning rule. `pop-grind` is the reference implementation, and `pop-grind grind --seed 0x… --difficulty D` runs it by hand.

To grind and send separately, `pop grind --out sol.json` writes a solution file, and `pop mint --solution sol.json` proves and sends it. A solution is valid for about 10 minutes, and only while its height is still free. The file holds the secret salt that hides the recipient in the block's proof of work: anyone with it can tell that the block was mined for that address. `pop` writes it with mode 600; keep it private and delete it once it is sent.
