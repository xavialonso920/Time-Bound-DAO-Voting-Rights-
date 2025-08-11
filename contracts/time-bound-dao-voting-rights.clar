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

(define-data-var next-proposal-id uint u1)
(define-data-var dao-name (string-ascii 50) "Time-Bound DAO")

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
    quorum-required: uint
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, power-used: uint }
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
    current-block: stacks-block-height
  })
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
        quorum-required: quorum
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
    )
    (asserts! (>= stacks-block-height (get end-block proposal)) err-voting-ended)
    (asserts! (not (get executed status)) err-invalid-proposal)
    (asserts! (get passed status) err-insufficient-voting-power)
    
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal { executed: true })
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

(define-public (set-dao-name (new-name (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set dao-name new-name)
    (ok true)
  )
)