# ⏰ Time-Bound DAO Voting Rights

🏛️ A smart contract that demonstrates token decay mechanics in decentralized governance

## 🎯 Overview

This Clarity smart contract implements a DAO (Decentralized Autonomous Organization) where voting power naturally decays over time, encouraging active participation and preventing power concentration. The contract teaches token decay principles through practical governance mechanics.

## ✨ Key Features

- 📉 **Token Decay**: Voting power decreases by 10 units per block
- 🔄 **Power Refresh**: Members can restore voting power to maximum (1000 units)
- 🗳️ **Proposal System**: Create and vote on governance proposals
- ⏳ **Time-Bound Voting**: 1440 block voting periods
- 🤝 **Power Delegation**: Transfer voting power between members
- 📊 **Quorum Requirements**: Configurable participation thresholds

## 🚀 Quick Start

### Prerequisites
- Clarinet installed
- Stacks wallet or testing environment

### Installation
```bash
git clone <repository-url>
cd time-bound-dao-voting-rights
clarinet check
clarinet test
```

## 📋 Usage Instructions

### 1. 👥 Join the DAO
```clarity
(contract-call? .time-bound-dao-voting-rights join-dao)
```

### 2. 🔋 Refresh Voting Power
```clarity
(contract-call? .time-bound-dao-voting-rights refresh-voting-power)
```

### 3. 📝 Create a Proposal
```clarity
(contract-call? .time-bound-dao-voting-rights create-proposal 
  "Proposal Title" 
  "Detailed description of the proposal" 
  u100) ;; quorum requirement
```

### 4. 🗳️ Vote on Proposals
```clarity
;; Vote YES
(contract-call? .time-bound-dao-voting-rights vote u1 true)

;; Vote NO
(contract-call? .time-bound-dao-voting-rights vote u1 false)
```

### 5. ⚡ Execute Passed Proposals
```clarity
(contract-call? .time-bound-dao-voting-rights execute-proposal u1)
```

### 6. 🔄 Delegate Voting Power
```clarity
(contract-call? .time-bound-dao-voting-rights delegate-power 
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7 
  u100) ;; delegate 100 voting power
```

## 🔍 Read-Only Functions

### Check Your Voting Power
```clarity
(contract-call? .time-bound-dao-voting-rights calculate-current-voting-power tx-sender)
```

### View Member Information
```clarity
(contract-call? .time-bound-dao-voting-rights get-member-info 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
```

### Check Proposal Details
```clarity
(contract-call? .time-bound-dao-voting-rights get-proposal u1)
```

### Get Proposal Status
```clarity
(contract-call? .time-bound-dao-voting-rights get-proposal-status u1)
```

### View DAO Statistics
```clarity
(contract-call? .time-bound-dao-voting-rights get-dao-stats)
```

## ⚙️ Contract Parameters

| Parameter | Value | Description |
|-----------|-------|-------------|
| `decay-rate` | 10 | Voting power lost per block |
| `max-voting-power` | 1000 | Maximum voting power when refreshed |
| `voting-period` | 1440 | Blocks per voting period (~10 days) |
| `min-voting-power` | 1 | Minimum voting power threshold |

## 🎓 Learning Concepts

### Token Decay Mechanics
- Voting power automatically decreases over time
- Encourages regular participation and engagement
- Prevents dormant accounts from controlling governance

### Time-Based Governance
- Fixed voting periods create predictable governance cycles
- Time constraints ensure timely decision-making
- Historical participation tracking via contributions counter

### Dynamic Power Distribution
- Power delegation enables flexible governance structures
- Refresh mechanism allows re-engagement at any time
- Quorum requirements ensure adequate participation

## 🧪 Testing

```bash
# Run all tests
clarinet test

# Check contract syntax
clarinet check

# Deploy to local testnet
clarinet integrate
```

## 📊 Example Scenarios

### Scenario 1: Active Member
1. Join DAO → Get 1000 voting power
2. Vote on proposal → Use some power, contribute to governance
3. Wait 50 blocks → Power decays by 500 units
4. Refresh power → Back to 1000 units

### Scenario 2: Power Delegation
1. Member A delegates 200 power to Member B
2. Member B can vote with increased power
3. Both members' power continues to decay over time
4. Either can refresh to restore maximum power

### Scenario 3: Proposal Lifecycle
1. Create proposal with 100 quorum requirement
2. Members vote during 1440 block period
3. If quorum met and majority YES → Proposal passes
4. After voting period ends → Execute proposal

## 🛡️ Security Features

- ✅ Member-only proposal creation
- ✅ One vote per member per proposal
- ✅ Minimum voting power requirements
- ✅ Time-bound voting periods
- ✅ Owner-only administrative functions
- ✅ Overflow protection in calculations

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch
3. Add tests for new functionality
4. Ensure all tests pass
5. Submit a pull request

## 📄 License

This project is open source and available under the MIT License.

---

*Built with ❤️ for the Stacks blockchain ecosystem*
