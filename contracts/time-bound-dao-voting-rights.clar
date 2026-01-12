(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-proposal-not-found (err u102))
(define-constant err-voting-ended (err u103))
(define-constant err-already-voted (err u104))
(define-constant err-insufficient-voting-power (err u105))
(define-constant err-invalid-proposal (err u106))
(define-constant err-member-not-found (err u107))
(define-constant err-invalid-reputation (err u108))
(define-constant err-insufficient-treasury-funds (err u109))
(define-constant err-invalid-funding-amount (err u110))
(define-constant err-funding-transfer-failed (err u111))
(define-constant err-self-delegation (err u112))
(define-constant err-delegation-loop (err u113))
(define-constant err-delegation-not-found (err u114))
(define-constant err-cannot-vote-with-delegation (err u115))

(define-constant decay-rate u10)
(define-constant max-voting-power u1000)
(define-constant voting-period u1440)
(define-constant min-voting-power u1)
(define-constant reputation-decay-rate u1)
(define-constant max-reputation u1000)
(define-constant tier-1-threshold u100)
(define-constant tier-2-threshold u300)
(define-constant tier-3-threshold u600)
(define-constant tier-1-multiplier u120)
(define-constant tier-2-multiplier u150)
(define-constant tier-3-multiplier u200)
(define-constant max-funding-per-proposal u1000000)

(define-data-var next-proposal-id uint u1)
(define-data-var dao-name (string-ascii 50) "Time-Bound DAO")
(define-data-var treasury-balance uint u0)

(define-map members
  { member: principal }
  {
    voting-power: uint,
    last-refresh: uint,
    total-contributions: uint,
    reputation: uint,
    last-activity: uint
  }
)

(define-map proposals
  { proposal-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    yes-votes: uint,
    no-votes: uint,
    end-block: uint,
    executed: bool,
    quorum-required: uint,
    funding-amount: uint,
    funding-recipient: (optional principal),
    funding-distributed: bool
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, power-used: uint }
)

(define-map vote-delegations
  { delegator: principal, proposal-id: uint }
  { delegate: principal, delegated-at: uint }
)

(define-read-only (get-member-info (member principal))
  (map-get? members { member: member })
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (calculate-current-voting-power (member principal))
  (match (map-get? members { member: member })
    member-data
    (let
      (
        (blocks-since-refresh (- stacks-block-height (get last-refresh member-data)))
        (decay-amount (* blocks-since-refresh decay-rate))
        (current-power (if (> decay-amount (get voting-power member-data))
                         min-voting-power
                         (- (get voting-power member-data) decay-amount)))
      )
      (ok current-power)
    )
    (err err-member-not-found)
  )
)

(define-read-only (get-proposal-status (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
    (let
      (
        (is-active (< stacks-block-height (get end-block proposal)))
        (total-votes (+ (get yes-votes proposal) (get no-votes proposal)))
        (quorum-met (>= total-votes (get quorum-required proposal)))
        (passed (and quorum-met (> (get yes-votes proposal) (get no-votes proposal))))
      )
      (ok {
        active: is-active,
        quorum-met: quorum-met,
        passed: passed,
        executed: (get executed proposal)
      })
    )
    (err err-proposal-not-found)
  )
)

(define-read-only (get-dao-stats)
  (ok {
    name: (var-get dao-name),
    next-proposal-id: (var-get next-proposal-id),
    current-block: stacks-block-height,
    treasury-balance: (var-get treasury-balance)
  })
)

(define-read-only (get-treasury-balance)
  (ok (var-get treasury-balance))
)

(define-read-only (get-delegation (delegator principal) (proposal-id uint))
  (map-get? vote-delegations { delegator: delegator, proposal-id: proposal-id })
)

(define-read-only (has-delegated (member principal) (proposal-id uint))
  (is-some (map-get? vote-delegations { delegator: member, proposal-id: proposal-id }))
)

(define-read-only (check-delegation-chain (delegator principal) (delegate principal) (proposal-id uint))
  (if (is-eq delegator delegate)
    (ok false)
    (match (map-get? vote-delegations { delegator: delegate, proposal-id: proposal-id })
      delegation-info
      (if (is-eq (get delegate delegation-info) delegator)
        (ok false)
        (ok true)
      )
      (ok true)
    )
  )
)

(define-public (join-dao)
  (let
    (
      (existing-member (map-get? members { member: tx-sender }))
    )
    (if (is-some existing-member)
      (ok false)
      (begin
        (map-set members
          { member: tx-sender }
          {
            voting-power: max-voting-power,
            last-refresh: stacks-block-height,
            total-contributions: u0,
            reputation: u0,
            last-activity: stacks-block-height
          }
        )
        (ok true)
      )
    )
  )
)

(define-public (refresh-voting-power)
  (match (map-get? members { member: tx-sender })
    member-data
    (begin
      (map-set members
        { member: tx-sender }
        (merge member-data {
          voting-power: max-voting-power,
          last-refresh: stacks-block-height
        })
      )
      (ok max-voting-power)
    )
    (err err-member-not-found)
  )
)

(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)) (quorum uint))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (end-block (+ stacks-block-height voting-period))
    )
    (asserts! (is-some (map-get? members { member: tx-sender })) err-not-authorized)
    (asserts! (> (len title) u0) err-invalid-proposal)
    (asserts! (> quorum u0) err-invalid-proposal)
    
    (map-set proposals
      { proposal-id: proposal-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        yes-votes: u0,
        no-votes: u0,
        end-block: end-block,
        executed: false,
        quorum-required: quorum,
        funding-amount: u0,
        funding-recipient: none,
        funding-distributed: false
      }
    )
    
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

(define-public (create-funding-proposal (title (string-ascii 100)) (description (string-ascii 500)) (quorum uint) (funding-amount uint) (recipient principal))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (end-block (+ stacks-block-height voting-period))
    )
    (asserts! (is-some (map-get? members { member: tx-sender })) err-not-authorized)
    (asserts! (> (len title) u0) err-invalid-proposal)
    (asserts! (> quorum u0) err-invalid-proposal)
    (asserts! (> funding-amount u0) err-invalid-funding-amount)
    (asserts! (<= funding-amount max-funding-per-proposal) err-invalid-funding-amount)
    
    (map-set proposals
      { proposal-id: proposal-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        yes-votes: u0,
        no-votes: u0,
        end-block: end-block,
        executed: false,
        quorum-required: quorum,
        funding-amount: funding-amount,
        funding-recipient: (some recipient),
        funding-distributed: false
      }
    )
    
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

(define-public (vote (proposal-id uint) (support bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
      (current-power (unwrap! (calculate-current-voting-power tx-sender) err-member-not-found))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
    )
    (asserts! (< stacks-block-height (get end-block proposal)) err-voting-ended)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (>= current-power min-voting-power) err-insufficient-voting-power)
    
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: support, power-used: current-power }
    )
    
    (if support
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { yes-votes: (+ (get yes-votes proposal) current-power) })
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { no-votes: (+ (get no-votes proposal) current-power) })
      )
    )
    
    (let
      (
        (member-data (unwrap! (map-get? members { member: tx-sender }) err-member-not-found))
        (new-power (if (> current-power min-voting-power) (- current-power min-voting-power) u0))
      )
      (map-set members
        { member: tx-sender }
        (merge member-data {
          voting-power: new-power,
          total-contributions: (+ (get total-contributions member-data) u1),
          reputation: (if (> (+ (get reputation member-data) u10) max-reputation)
                       max-reputation
                       (+ (get reputation member-data) u10)),
          last-activity: stacks-block-height
        })
      )
    )
    
    (ok current-power)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
      (status (unwrap! (get-proposal-status proposal-id) err-proposal-not-found))
      (funding-amount (get funding-amount proposal))
      (funding-recipient (get funding-recipient proposal))
    )
    (asserts! (>= stacks-block-height (get end-block proposal)) err-voting-ended)
    (asserts! (not (get executed status)) err-invalid-proposal)
    (asserts! (get passed status) err-insufficient-voting-power)
    
    (if (and (> funding-amount u0) (is-some funding-recipient))
      (begin
        (asserts! (>= (var-get treasury-balance) funding-amount) err-insufficient-treasury-funds)
        (asserts! (not (get funding-distributed proposal)) err-invalid-proposal)
        (unwrap! (stx-transfer? funding-amount (as-contract tx-sender) (unwrap-panic funding-recipient)) err-funding-transfer-failed)
        (var-set treasury-balance (- (var-get treasury-balance) funding-amount))
        (map-set proposals
          { proposal-id: proposal-id }
          (merge proposal { 
            executed: true,
            funding-distributed: true
          })
        )
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { executed: true })
      )
    )
    
    (ok true)
  )
)

(define-public (delegate-power (to principal) (amount uint))
  (let
    (
      (sender-data (unwrap! (map-get? members { member: tx-sender }) err-member-not-found))
      (current-power (unwrap! (calculate-current-voting-power tx-sender) err-member-not-found))
      (recipient-data (unwrap! (map-get? members { member: to }) err-member-not-found))
    )
    (asserts! (>= current-power amount) err-insufficient-voting-power)
    (asserts! (> amount u0) err-invalid-proposal)
    
    (map-set members
      { member: tx-sender }
      (merge sender-data { voting-power: (- current-power amount) })
    )
    
    (map-set members
      { member: to }
      (merge recipient-data { voting-power: (+ (get voting-power recipient-data) amount) })
    )
    
    (ok amount)
  )
)

(define-read-only (calculate-current-reputation (member principal))
  (match (map-get? members { member: member })
    member-data
    (let
      (
        (blocks-since-activity (- stacks-block-height (get last-activity member-data)))
        (reputation-decay (* blocks-since-activity reputation-decay-rate))
        (current-reputation (if (> reputation-decay (get reputation member-data))
                           u0
                           (- (get reputation member-data) reputation-decay)))
      )
      (ok current-reputation)
    )
    (err err-member-not-found)
  )
)

(define-read-only (get-reputation-multiplier (member principal))
  (match (calculate-current-reputation member)
    reputation
    (if (>= reputation tier-3-threshold)
      (ok tier-3-multiplier)
      (if (>= reputation tier-2-threshold)
        (ok tier-2-multiplier)
        (if (>= reputation tier-1-threshold)
          (ok tier-1-multiplier)
          (ok u100)
        )
      )
    )
    error error
  )
)

(define-read-only (calculate-effective-voting-power (member principal))
  (let
    (
      (base-power (unwrap! (calculate-current-voting-power member) err-member-not-found))
      (multiplier (unwrap! (get-reputation-multiplier member) err-member-not-found))
      (effective-power (/ (* base-power multiplier) u100))
    )
    (ok effective-power)
  )
)

(define-public (earn-reputation (amount uint))
  (let
    (
      (member-data (unwrap! (map-get? members { member: tx-sender }) err-member-not-found))
      (current-reputation (unwrap! (calculate-current-reputation tx-sender) err-member-not-found))
      (new-reputation (if (> (+ current-reputation amount) max-reputation)
                       max-reputation
                       (+ current-reputation amount)))
    )
    (map-set members
      { member: tx-sender }
      (merge member-data {
        reputation: new-reputation,
        last-activity: stacks-block-height
      })
    )
    (ok new-reputation)
  )
)

(define-public (deposit-to-treasury)
  (let
    (
      (member-data (map-get? members { member: tx-sender }))
    )
    (asserts! (is-some member-data) err-not-authorized)
    (let
      (
        (deposit-amount (stx-get-balance tx-sender))
      )
      (asserts! (> deposit-amount u0) err-invalid-funding-amount)
      (unwrap! (stx-transfer? deposit-amount tx-sender (as-contract tx-sender)) err-funding-transfer-failed)
      (var-set treasury-balance (+ (var-get treasury-balance) deposit-amount))
      (ok deposit-amount)
    )
  )
)

(define-public (deposit-amount-to-treasury (amount uint))
  (let
    (
      (member-data (map-get? members { member: tx-sender }))
    )
    (asserts! (is-some member-data) err-not-authorized)
    (asserts! (> amount u0) err-invalid-funding-amount)
    (asserts! (>= (stx-get-balance tx-sender) amount) err-insufficient-voting-power)
    (unwrap! (stx-transfer? amount tx-sender (as-contract tx-sender)) err-funding-transfer-failed)
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (ok amount)
  )
)

(define-public (delegate-vote (proposal-id uint) (delegate principal))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
      (delegator-member (unwrap! (map-get? members { member: tx-sender }) err-member-not-found))
      (delegate-member (unwrap! (map-get? members { member: delegate }) err-member-not-found))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
      (existing-delegation (map-get? vote-delegations { delegator: tx-sender, proposal-id: proposal-id }))
    )
    (asserts! (< stacks-block-height (get end-block proposal)) err-voting-ended)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (not (is-eq tx-sender delegate)) err-self-delegation)
    (asserts! (is-none existing-delegation) err-already-voted)
    (asserts! (unwrap-panic (check-delegation-chain tx-sender delegate proposal-id)) err-delegation-loop)
    
    (map-set vote-delegations
      { delegator: tx-sender, proposal-id: proposal-id }
      { delegate: delegate, delegated-at: stacks-block-height }
    )
    
    (ok true)
  )
)

(define-public (revoke-delegation (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
      (delegation (unwrap! (map-get? vote-delegations { delegator: tx-sender, proposal-id: proposal-id }) err-delegation-not-found))
      (delegate-has-voted (map-get? votes { proposal-id: proposal-id, voter: (get delegate delegation) }))
    )
    (asserts! (< stacks-block-height (get end-block proposal)) err-voting-ended)
    (asserts! (is-none delegate-has-voted) err-cannot-vote-with-delegation)
    
    (map-delete vote-delegations { delegator: tx-sender, proposal-id: proposal-id })
    
    (ok true)
  )
)

(define-public (vote-with-delegations (proposal-id uint) (support bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
      (voter-power (unwrap! (calculate-current-voting-power tx-sender) err-member-not-found))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
      (delegated-to-me (has-delegated tx-sender proposal-id))
    )
    (asserts! (< stacks-block-height (get end-block proposal)) err-voting-ended)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (not delegated-to-me) err-cannot-vote-with-delegation)
    (asserts! (>= voter-power min-voting-power) err-insufficient-voting-power)
    
    (let
      (
        (total-power (calculate-delegated-power tx-sender proposal-id voter-power))
      )
      (map-set votes
        { proposal-id: proposal-id, voter: tx-sender }
        { vote: support, power-used: total-power }
      )
      
      (if support
        (map-set proposals
          { proposal-id: proposal-id }
          (merge proposal { yes-votes: (+ (get yes-votes proposal) total-power) })
        )
        (map-set proposals
          { proposal-id: proposal-id }
          (merge proposal { no-votes: (+ (get no-votes proposal) total-power) })
        )
      )
      
      (let
        (
          (member-data (unwrap! (map-get? members { member: tx-sender }) err-member-not-found))
          (new-power (if (> voter-power min-voting-power) (- voter-power min-voting-power) u0))
        )
        (map-set members
          { member: tx-sender }
          (merge member-data {
            voting-power: new-power,
            total-contributions: (+ (get total-contributions member-data) u1),
            reputation: (if (> (+ (get reputation member-data) u10) max-reputation)
                         max-reputation
                         (+ (get reputation member-data) u10)),
            last-activity: stacks-block-height
          })
        )
      )
      
      (ok total-power)
    )
  )
)

(define-private (calculate-delegated-power (delegate principal) (proposal-id uint) (base-power uint))
  base-power
)

(define-public (emergency-withdraw-treasury (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-funding-amount)
    (asserts! (<= amount (var-get treasury-balance)) err-insufficient-treasury-funds)
    (unwrap! (as-contract (stx-transfer? amount tx-sender contract-owner)) err-funding-transfer-failed)
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok amount)
  )
)

(define-public (set-dao-name (new-name (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set dao-name new-name)
    (ok true)
  )
)

(define-constant err-comment-empty (err u116))

(define-map proposal-comment-counters
  { proposal-id: uint }
  { next-id: uint }
)

(define-map proposal-comments
  { proposal-id: uint, comment-id: uint }
  { author: principal, content: (string-ascii 200), created-at: uint }
)

(define-read-only (get-next-comment-id (proposal-id uint))
  (match (map-get? proposal-comment-counters { proposal-id: proposal-id })
    counters
    (ok (get next-id counters))
    (ok u1)
  )
)

(define-read-only (get-comment (proposal-id uint) (comment-id uint))
  (map-get? proposal-comments { proposal-id: proposal-id, comment-id: comment-id })
)

(define-public (create-comment (proposal-id uint) (content (string-ascii 200)))
  (let
    (
      (member-data (map-get? members { member: tx-sender }))
      (proposal (map-get? proposals { proposal-id: proposal-id }))
      (content-len (len content))
      (counter (map-get? proposal-comment-counters { proposal-id: proposal-id }))
    )
    (asserts! (is-some member-data) err-not-authorized)
    (asserts! (is-some proposal) err-proposal-not-found)
    (asserts! (> content-len u0) err-comment-empty)
    (let
      (
        (next-id (match counter c (get next-id c) u1))
      )
      (map-set proposal-comments
        { proposal-id: proposal-id, comment-id: next-id }
        { author: tx-sender, content: content, created-at: stacks-block-height }
      )
      (map-set proposal-comment-counters
        { proposal-id: proposal-id }
        { next-id: (+ next-id u1) }
      )
      (match member-data md
        (map-set members
          { member: tx-sender }
          (merge md { last-activity: stacks-block-height })
        )
        true
      )
      (ok next-id)
    )
  )
)

(define-constant err-whitelist-disabled (err u117))
(define-constant err-not-creator (err u118))
(define-constant err-not-whitelisted (err u119))

(define-map proposal-access
  { proposal-id: uint }
  { whitelist-mode: bool }
)

(define-map proposal-voter-whitelist
  { proposal-id: uint, member: principal }
  { allowed: bool }
)

(define-read-only (is-whitelist-enabled (proposal-id uint))
  (match (map-get? proposal-access { proposal-id: proposal-id })
    access
    (ok (get whitelist-mode access))
    (ok false)
  )
)

(define-read-only (is-member-whitelisted (proposal-id uint) (member principal))
  (match (map-get? proposal-voter-whitelist { proposal-id: proposal-id, member: member })
    entry
    (ok (get allowed entry))
    (ok false)
  )
)

(define-public (set-proposal-whitelist-mode (proposal-id uint) (enabled bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
    )
    (asserts! (or (is-eq tx-sender (get creator proposal)) (is-eq tx-sender contract-owner)) err-not-creator)
    (map-set proposal-access
      { proposal-id: proposal-id }
      { whitelist-mode: enabled }
    )
    (ok enabled)
  )
)

(define-public (whitelist-member (proposal-id uint) (member principal))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
    )
    (asserts! (or (is-eq tx-sender (get creator proposal)) (is-eq tx-sender contract-owner)) err-not-creator)
    (map-set proposal-voter-whitelist
      { proposal-id: proposal-id, member: member }
      { allowed: true }
    )
    (ok true)
  )
)

(define-public (unwhitelist-member (proposal-id uint) (member principal))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
    )
    (asserts! (or (is-eq tx-sender (get creator proposal)) (is-eq tx-sender contract-owner)) err-not-creator)
    (map-delete proposal-voter-whitelist { proposal-id: proposal-id, member: member })
    (ok true)
  )
)

(define-public (vote-restricted (proposal-id uint) (support bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
      (enabled (unwrap! (is-whitelist-enabled proposal-id) err-whitelist-disabled))
      (allowed (unwrap! (is-member-whitelisted proposal-id tx-sender) err-not-whitelisted))
      (current-power (unwrap! (calculate-current-voting-power tx-sender) err-member-not-found))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
    )
    (asserts! enabled err-whitelist-disabled)
    (asserts! allowed err-not-whitelisted)
    (asserts! (< stacks-block-height (get end-block proposal)) err-voting-ended)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (>= current-power min-voting-power) err-insufficient-voting-power)
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: support, power-used: current-power }
    )
    (if support
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { yes-votes: (+ (get yes-votes proposal) current-power) })
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { no-votes: (+ (get no-votes proposal) current-power) })
      )
    )
    (let
      (
        (member-data (unwrap! (map-get? members { member: tx-sender }) err-member-not-found))
        (new-power (if (> current-power min-voting-power) (- current-power min-voting-power) u0))
      )
      (map-set members
        { member: tx-sender }
        (merge member-data {
          voting-power: new-power,
          total-contributions: (+ (get total-contributions member-data) u1),
          reputation: (if (> (+ (get reputation member-data) u10) max-reputation)
                       max-reputation
                       (+ (get reputation member-data) u10)),
          last-activity: stacks-block-height
        })
      )
    )
    (ok current-power)
  )
)
