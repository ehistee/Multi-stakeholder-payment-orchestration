import { describe, it, expect, beforeEach } from 'vitest';

// Mock Clarinet environment for testing
const mockClarinet = {
  accounts: [
    'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM', // deployer/owner
    'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5', // stakeholder1
    'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG', // stakeholder2
    'ST2JHG361ZXG51QTKY2NQCVBPPRRE2KZB1HR05NNC'  // payer
  ],
  txSender: 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM'
};

// Mock contract functions
class PaymentOrchestrationContract {
  constructor() {
    this.schemes = new Map();
    this.stakeholders = new Map();
    this.payments = new Map();
    this.distributions = new Map();
    this.balances = new Map();
    this.schemeIdNonce = 0;
    this.paymentIdNonce = 0;
    this.globalCounter = 0;
    this.contractActive = true;
    this.owner = mockClarinet.accounts[0];
  }

  createPaymentScheme(name, sender = this.owner) {
    if (sender !== this.owner) {
      return { success: false, error: 'ERR-OWNER-ONLY' };
    }
    
    const schemeId = this.schemeIdNonce++;
    const scheme = {
      name,
      active: true,
      totalPercentage: 0,
      createdBy: sender,
      creationCounter: this.globalCounter++
    };
    
    this.schemes.set(schemeId, scheme);
    return { success: true, value: schemeId };
  }

  addStakeholder(schemeId, stakeholder, percentage, sender = this.owner) {
    if (sender !== this.owner) {
      return { success: false, error: 'ERR-OWNER-ONLY' };
    }

    const scheme = this.schemes.get(schemeId);
    if (!scheme) {
      return { success: false, error: 'ERR-NOT-FOUND' };
    }

    const newTotal = scheme.totalPercentage + percentage;
    if (newTotal > 100 || percentage <= 0) {
      return { success: false, error: 'ERR-INVALID-PERCENTAGE' };
    }

    const stakeholderKey = `${schemeId}-${stakeholder}`;
    if (this.stakeholders.has(stakeholderKey)) {
      return { success: false, error: 'ERR-ALREADY-EXISTS' };
    }

    this.stakeholders.set(stakeholderKey, {
      percentage,
      additionCounter: this.globalCounter++
    });

    scheme.totalPercentage = newTotal;
    return { success: true, value: true };
  }

  executePayment(schemeId, amount, sender) {
    const scheme = this.schemes.get(schemeId);
    if (!scheme) {
      return { success: false, error: 'ERR-NOT-FOUND' };
    }

    if (!scheme.active || amount <= 0) {
      return { success: false, error: 'ERR-SCHEME-INACTIVE' };
    }

    const paymentId = this.paymentIdNonce++;
    const payment = {
      schemeId,
      totalAmount: amount,
      payer: sender,
      executionCounter: this.globalCounter++,
      status: 'pending'
    };

    this.payments.set(paymentId, payment);
    return { success: true, value: paymentId };
  }

  setStakeholderDistribution(paymentId, stakeholder, sender) {
    const payment = this.payments.get(paymentId);
    if (!payment) {
      return { success: false, error: 'ERR-NOT-FOUND' };
    }

    if (sender !== payment.payer) {
      return { success: false, error: 'ERR-OWNER-ONLY' };
    }

    const stakeholderKey = `${payment.schemeId}-${stakeholder}`;
    const stakeholderInfo = this.stakeholders.get(stakeholderKey);
    if (!stakeholderInfo) {
      return { success: false, error: 'ERR-INVALID-STAKEHOLDER' };
    }

    const distributionAmount = Math.floor(
      (payment.totalAmount * stakeholderInfo.percentage) / 100
    );

    if (distributionAmount <= 0) {
      return { success: false, error: 'ERR-ZERO-AMOUNT' };
    }

    const distributionKey = `${paymentId}-${stakeholder}`;
    this.distributions.set(distributionKey, {
      amount: distributionAmount,
      claimed: false,
      distributionCounter: this.globalCounter++
    });

    // Update stakeholder balance
    const currentBalance = this.balances.get(stakeholder) || { totalUnclaimed: 0 };
    this.balances.set(stakeholder, {
      totalUnclaimed: currentBalance.totalUnclaimed + distributionAmount
    });

    return { success: true, value: distributionAmount };
  }

  claimPayment(paymentId, sender) {
    const distributionKey = `${paymentId}-${sender}`;
    const distribution = this.distributions.get(distributionKey);
    
    if (!distribution) {
      return { success: false, error: 'ERR-NOT-FOUND' };
    }

    if (distribution.claimed) {
      return { success: false, error: 'ERR-ALREADY-CLAIMED' };
    }

    distribution.claimed = true;
    
    // Update balance
    const balance = this.balances.get(sender);
    if (balance) {
      balance.totalUnclaimed -= distribution.amount;
    }

    return { success: true, value: distribution.amount };
  }

  getPaymentScheme(schemeId) {
    return this.schemes.get(schemeId) || null;
  }

  getStakeholderInfo(schemeId, stakeholder) {
    const key = `${schemeId}-${stakeholder}`;
    return this.stakeholders.get(key) || null;
  }

  getStakeholderBalance(stakeholder) {
    return this.balances.get(stakeholder) || { totalUnclaimed: 0 };
  }
}

describe('Multi-Stakeholder Payment Orchestration Contract', () => {
  let contract;
  let owner, stakeholder1, stakeholder2, payer;

  beforeEach(() => {
    contract = new PaymentOrchestrationContract();
    [owner, stakeholder1, stakeholder2, payer] = mockClarinet.accounts;
  });

  describe('Payment Scheme Management', () => {
    it('should create a new payment scheme', () => {
      const result = contract.createPaymentScheme('Test Scheme');
      
      expect(result.success).toBe(true);
      expect(result.value).toBe(0);
      
      const scheme = contract.getPaymentScheme(0);
      expect(scheme.name).toBe('Test Scheme');
      expect(scheme.active).toBe(true);
      expect(scheme.totalPercentage).toBe(0);
    });

    it('should reject scheme creation from non-owner', () => {
      const result = contract.createPaymentScheme('Test Scheme', stakeholder1);
      
      expect(result.success).toBe(false);
      expect(result.error).toBe('ERR-OWNER-ONLY');
    });
  });

  describe('Stakeholder Management', () => {
    let schemeId;

    beforeEach(() => {
      const result = contract.createPaymentScheme('Test Scheme');
      schemeId = result.value;
    });

    it('should add stakeholders to a scheme', () => {
      const result1 = contract.addStakeholder(schemeId, stakeholder1, 60);
      const result2 = contract.addStakeholder(schemeId, stakeholder2, 40);
      
      expect(result1.success).toBe(true);
      expect(result2.success).toBe(true);
      
      const scheme = contract.getPaymentScheme(schemeId);
      expect(scheme.totalPercentage).toBe(100);
      
      const stakeholder1Info = contract.getStakeholderInfo(schemeId, stakeholder1);
      expect(stakeholder1Info.percentage).toBe(60);
      
      const stakeholder2Info = contract.getStakeholderInfo(schemeId, stakeholder2);
      expect(stakeholder2Info.percentage).toBe(40);
    });

    it('should reject invalid percentage allocations', () => {
      contract.addStakeholder(schemeId, stakeholder1, 60);
      
      const result = contract.addStakeholder(schemeId, stakeholder2, 50); // Would exceed 100%
      
      expect(result.success).toBe(false);
      expect(result.error).toBe('ERR-INVALID-PERCENTAGE');
    });

    it('should prevent duplicate stakeholders', () => {
      contract.addStakeholder(schemeId, stakeholder1, 50);
      
      const result = contract.addStakeholder(schemeId, stakeholder1, 30);
      
      expect(result.success).toBe(false);
      expect(result.error).toBe('ERR-ALREADY-EXISTS');
    });
  });

  describe('Payment Execution and Distribution', () => {
    let schemeId;

    beforeEach(() => {
      const createResult = contract.createPaymentScheme('Test Scheme');
      schemeId = createResult.value;
      
      contract.addStakeholder(schemeId, stakeholder1, 60);
      contract.addStakeholder(schemeId, stakeholder2, 40);
    });

    it('should execute payment and distribute to stakeholders', () => {
      const paymentResult = contract.executePayment(schemeId, 1000, payer);
      expect(paymentResult.success).toBe(true);
      
      const paymentId = paymentResult.value;
      
      // Set distributions
      const dist1 = contract.setStakeholderDistribution(paymentId, stakeholder1, payer);
      const dist2 = contract.setStakeholderDistribution(paymentId, stakeholder2, payer);
      
      expect(dist1.success).toBe(true);
      expect(dist1.value).toBe(600); // 60% of 1000
      
      expect(dist2.success).toBe(true);
      expect(dist2.value).toBe(400); // 40% of 1000
      
      // Check balances
      const balance1 = contract.getStakeholderBalance(stakeholder1);
      const balance2 = contract.getStakeholderBalance(stakeholder2);
      
      expect(balance1.totalUnclaimed).toBe(600);
      expect(balance2.totalUnclaimed).toBe(400);
    });

    it('should allow stakeholders to claim their payments', () => {
      const paymentResult = contract.executePayment(schemeId, 1000, payer);
      const paymentId = paymentResult.value;
      
      contract.setStakeholderDistribution(paymentId, stakeholder1, payer);
      
      const claimResult = contract.claimPayment(paymentId, stakeholder1);
      
      expect(claimResult.success).toBe(true);
      expect(claimResult.value).toBe(600);
      
      // Check balance is updated
      const balance = contract.getStakeholderBalance(stakeholder1);
      expect(balance.totalUnclaimed).toBe(0);
    });

    it('should prevent double claiming', () => {
      const paymentResult = contract.executePayment(schemeId, 1000, payer);
      const paymentId = paymentResult.value;
      
      contract.setStakeholderDistribution(paymentId, stakeholder1, payer);
      contract.claimPayment(paymentId, stakeholder1);
      
      const secondClaim = contract.claimPayment(paymentId, stakeholder1);
      
      expect(secondClaim.success).toBe(false);
      expect(secondClaim.error).toBe('ERR-ALREADY-CLAIMED');
    });

    it('should handle multiple payments correctly', () => {
      // First payment
      const payment1 = contract.executePayment(schemeId, 1000, payer);
      contract.setStakeholderDistribution(payment1.value, stakeholder1, payer);
      
      // Second payment
      const payment2 = contract.executePayment(schemeId, 500, payer);
      contract.setStakeholderDistribution(payment2.value, stakeholder1, payer);
      
      // Check total unclaimed balance
      const balance = contract.getStakeholderBalance(stakeholder1);
      expect(balance.totalUnclaimed).toBe(900); // 600 + 300
    });
  });

  describe('Error Handling', () => {
    it('should handle non-existent scheme', () => {
      const result = contract.executePayment(999, 1000, payer);
      
      expect(result.success).toBe(false);
      expect(result.error).toBe('ERR-NOT-FOUND');
    });

    it('should handle invalid payment amounts', () => {
      const createResult = contract.createPaymentScheme('Test Scheme');
      const schemeId = createResult.value;
      
      const result = contract.executePayment(schemeId, 0, payer);
      
      expect(result.success).toBe(false);
      expect(result.error).toBe('ERR-SCHEME-INACTIVE');
    });
  });
});