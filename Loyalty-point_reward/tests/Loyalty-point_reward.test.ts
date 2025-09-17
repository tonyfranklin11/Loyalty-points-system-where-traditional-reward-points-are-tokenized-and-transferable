import { describe, it, expect, beforeEach } from 'vitest'
import { Clarinet, Tx, Chain, Account, types } from '@hirosystems/clarinet-js'

describe('Loyalty Points Contract Tests', () => {
  let chain
  let accounts
  let deployer
  let merchant
  let user1
  let user2

  beforeEach(() => {
    const clarinet = new Clarinet()
    chain = clarinet.createEmptyChain()
    accounts = clarinet.getAccounts()
    
    deployer = accounts[0]
    merchant = accounts[1] 
    user1 = accounts[2]
    user2 = accounts[3]
  })

  describe('Contract Initialization', () => {
    it('should have zero total supply initially', () => {
      const block = chain.mineBlock([])
      
      const totalSupply = chain.callReadOnlyFn(
        'loyalty-points',
        'get-total-supply',
        [],
        deployer.address
      )
      
      expect(totalSupply.result).toBe('u0')
    })

    it('should not be paused initially', () => {
      const block = chain.mineBlock([])
      
      const isPaused = chain.callReadOnlyFn(
        'loyalty-points',
        'is-paused',
        [],
        deployer.address
      )
      
      expect(isPaused.result).toBe('false')
    })
  })

  describe('Merchant Management', () => {
    it('should allow contract owner to register a merchant', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'register-merchant',
          [
            types.principal(merchant.address),
            types.ascii('Test Merchant'),
            types.uint(2) // 2x multiplier
          ],
          deployer.address
        )
      ])

      expect(block.receipts[0].result).toBe('(ok true)')
      
      // Verify merchant is registered
      const merchantInfo = chain.callReadOnlyFn(
        'loyalty-points',
        'get-merchant-info',
        [types.principal(merchant.address)],
        deployer.address
      )
      
      expect(merchantInfo.result).toContain('name: "Test Merchant"')
      expect(merchantInfo.result).toContain('points-multiplier: u2')
      expect(merchantInfo.result).toContain('active: true')
    })

    it('should not allow non-owner to register merchants', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'register-merchant',
          [
            types.principal(merchant.address),
            types.ascii('Test Merchant'),
            types.uint(2)
          ],
          user1.address // Non-owner trying to register
        )
      ])

      expect(block.receipts[0].result).toBe('(err u100)') // ERR_UNAUTHORIZED
    })
  })

  describe('Point Operations', () => {
    beforeEach(() => {
      // Register merchant before each test
      chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'register-merchant',
          [
            types.principal(merchant.address),
            types.ascii('Test Merchant'),
            types.uint(3) // 3x multiplier
          ],
          deployer.address
        )
      ])
    })

    it('should allow authorized merchant to issue points', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'issue-points',
          [
            types.principal(user1.address),
            types.uint(100) // 100 base points
          ],
          merchant.address
        )
      ])

      expect(block.receipts[0].result).toBe('(ok u300)') // 100 * 3 multiplier
      
      // Check user balance
      const balance = chain.callReadOnlyFn(
        'loyalty-points',
        'get-balance',
        [types.principal(user1.address)],
        deployer.address
      )
      
      expect(balance.result).toBe('u300')
      
      // Check total supply updated
      const totalSupply = chain.callReadOnlyFn(
        'loyalty-points',
        'get-total-supply',
        [],
        deployer.address
      )
      
      expect(totalSupply.result).toBe('u300')
    })

    it('should not allow unauthorized users to issue points', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'issue-points',
          [
            types.principal(user1.address),
            types.uint(100)
          ],
          user2.address // Unauthorized user
        )
      ])

      expect(block.receipts[0].result).toBe('(err u100)') // ERR_UNAUTHORIZED
    })

    it('should allow users to transfer points', () => {
      // First, issue points to user1
      chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'issue-points',
          [types.principal(user1.address), types.uint(200)],
          merchant.address
        )
      ])

      // Transfer points from user1 to user2
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'transfer-points',
          [
            types.principal(user2.address),
            types.uint(300) // 300 points (200 * 3 multiplier = 600 total, transferring 300)
          ],
          user1.address
        )
      ])

      expect(block.receipts[0].result).toBe('(ok true)')
      
      // Check balances
      const user1Balance = chain.callReadOnlyFn(
        'loyalty-points',
        'get-balance',
        [types.principal(user1.address)],
        deployer.address
      )
      
      const user2Balance = chain.callReadOnlyFn(
        'loyalty-points',
        'get-balance',
        [types.principal(user2.address)],
        deployer.address
      )
      
      expect(user1Balance.result).toBe('u300') // 600 - 300
      expect(user2Balance.result).toBe('u300') // received 300
    })

    it('should not allow transfer with insufficient balance', () => {
      // Issue small amount to user1
      chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'issue-points',
          [types.principal(user1.address), types.uint(10)], // 10 * 3 = 30 points
          merchant.address
        )
      ])

      // Try to transfer more than available
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'transfer-points',
          [
            types.principal(user2.address),
            types.uint(100) // More than the 30 available
          ],
          user1.address
        )
      ])

      expect(block.receipts[0].result).toBe('(err u101)') // ERR_INSUFFICIENT_BALANCE
    })

    it('should allow users to redeem points', () => {
      // Issue points first
      chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'issue-points',
          [types.principal(user1.address), types.uint(100)], // 300 points total
          merchant.address
        )
      ])

      // Redeem points
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'redeem-points',
          [
            types.uint(150),
            types.ascii('Coffee purchase')
          ],
          user1.address
        )
      ])

      expect(block.receipts[0].result).toBe('(ok true)')
      
      // Check updated balance
      const balance = chain.callReadOnlyFn(
        'loyalty-points',
        'get-balance',
        [types.principal(user1.address)],
        deployer.address
      )
      
      expect(balance.result).toBe('u150') // 300 - 150
      
      // Check total supply decreased
      const totalSupply = chain.callReadOnlyFn(
        'loyalty-points',
        'get-total-supply',
        [],
        deployer.address
      )
      
      expect(totalSupply.result).toBe('u150') // 300 - 150 redeemed
    })
  })

  describe('User Profiles and Tiers', () => {
    beforeEach(() => {
      // Register merchant
      chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'register-merchant',
          [
            types.principal(merchant.address),
            types.ascii('Test Merchant'),
            types.uint(1) // 1x multiplier for easier calculation
          ],
          deployer.address
        )
      ])
    })

    it('should update user tier based on total earned points', () => {
      // Issue enough points to reach silver tier (1000+)
      chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'issue-points',
          [types.principal(user1.address), types.uint(1500)],
          merchant.address
        )
      ])

      const profile = chain.callReadOnlyFn(
        'loyalty-points',
        'get-user-profile',
        [types.principal(user1.address)],
        deployer.address
      )
      
      expect(profile.result).toContain('tier: "silver"')
      expect(profile.result).toContain('total-earned: u1500')
    })
  })

  describe('Admin Functions', () => {
    it('should allow owner to pause contract', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'toggle-pause',
          [],
          deployer.address
        )
      ])

      expect(block.receipts[0].result).toBe('(ok true)')
      
      const isPaused = chain.callReadOnlyFn(
        'loyalty-points',
        'is-paused',
        [],
        deployer.address
      )
      
      expect(isPaused.result).toBe('true')
    })

    it('should not allow non-owner to pause contract', () => {
      const block = chain.mineBlock([
        Tx.contractCall(
          'loyalty-points',
          'toggle-pause',
          [],
          user1.address
        )
      ])

      expect(block.receipts[0].result).toBe('(err u100)') // ERR_UNAUTHORIZED
    })
  })
})