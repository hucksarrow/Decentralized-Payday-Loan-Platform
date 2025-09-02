# 💰 Decentralized Payday Loan Platform

A responsible microcredit platform built on Stacks blockchain that provides payday loans based on verified real-time income data.

## 🚀 Features

- **Income Verification**: Authorized verifiers can confirm user income data
- **Risk-Based Lending**: Loan amounts calculated based on income-to-debt ratios
- **Liquidity Pool**: Community-driven lending through liquidity providers
- **Automated Interest**: Dynamic interest rates based on risk assessment
- **Loan Management**: Complete loan lifecycle from request to repayment
- **Liquidation System**: Overdue loan handling and recovery

## 📋 Contract Functions

### 👥 User Functions

#### `verify-income`
Authorized verifiers can update user income data
```clarity
(verify-income user-principal monthly-income-amount)
```

#### `request-loan`
Request a loan based on verified income (max 30% of monthly income)
```clarity
(request-loan loan-amount)
```

#### `repay-loan`
Repay your active loan with calculated interest
```clarity
(repay-loan)
```

### 💧 Liquidity Provider Functions

#### `provide-liquidity`
Add STX to the lending pool
```clarity
(provide-liquidity)
```

#### `withdraw-liquidity`
Remove your STX from the lending pool
```clarity
(withdraw-liquidity amount)
```

### 🔍 Read-Only Functions

#### `get-loan-details`
Get loan information for a borrower
```clarity
(get-loan-details borrower-principal)
```

#### `get-max-loan-amount`
Calculate maximum loan amount for a user
```clarity
(get-max-loan-amount user-principal)
```

#### `get-platform-stats`
View platform statistics and settings
```clarity
(get-platform-stats)
```

## 🛠️ Setup Instructions

1. **Deploy Contract**
   ```bash
   clarinet deploy
   ```

2. **Add Income Verifiers**
   ```bash
   clarinet console
   ```
   ```clarity
   (contract-call? .payday-loan add-income-verifier 'ST1VERIFIER...)
   ```

3. **Verify User Income**
   ```clarity
   (contract-call? .payday-loan verify-income 'ST1USER... u50000000)
   ```

4. **Provide Liquidity**
   ```clarity
   (contract-call? .payday-loan provide-liquidity)
   ```

5. **Request Loan**
   ```clarity
   (contract-call? .payday-loan request-loan u15000000)
   ```

## 💡 Usage Example

```clarity
;; 1. Verify income (by authorized verifier)
(contract-call? .payday-loan verify-income 'ST1BORROWER u5000000000)

;; 2. Check max loan amount
(contract-call? .payday-loan get-max-loan-amount 'ST1BORROWER)

;; 3. Request loan
(contract-call? .payday-loan request-loan u1500000000)

;; 4. Check repayment amount
(contract-call? .payday-loan calculate-repayment-amount 'ST1BORROWER)

;; 5. Repay loan
(contract-call? .payday-loan repay-loan)
```

## ⚙️ Configuration

- **Max Loan-to-Income Ratio**: 30% (3000 basis points)
- **Loan Duration**: 2016 blocks (~2 weeks)
- **Platform Fee**: 5% of interest (500 basis points)
- **Base Interest Rate**: 10% (1000 basis points)

## 🔒 Security Features

- Income verification through authorized verifiers only
- Loan amount caps based on verified income
- Automatic liquidation for overdue loans
- Platform fee collection for sustainability
- Single active loan per borrower limit

## 📊 Risk Management

- Dynamic interest rates based on loan-to-income ratio
- Income verification requirements
- Time-based loan duration limits
- Liquidity pool management
- Overdue loan liquidation system

## 🤝 Contributing

This is an MVP implementation. Future enhancements could include:
- Credit scoring system
- Multiple loan types
- Governance token integration
- Advanced risk assessment
- Mobile app integration

## ⚠️ Disclaimer

This is experimental software. Use at your own risk. Always verify contract code before interacting with real funds.
```

**Git Commit Message:**
```
feat: implement decentralized payday loan platform MVP with income verification and risk-based lending
```

```
```
