;; LabFund - Academic Research Funding Allocation
;; Governs research funding allocation and project prioritization
;; through peer-driven on-chain review on the Stacks blockchain.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-REGISTERED   (err u101))
(define-constant ERR-NOT-REGISTERED       (err u102))
(define-constant ERR-PROJECT-NOT-FOUND    (err u103))
(define-constant ERR-ALREADY-EXISTS       (err u104))
(define-constant ERR-INVALID-AMOUNT       (err u105))
(define-constant ERR-INSUFFICIENT-FUNDS   (err u106))
(define-constant ERR-VOTING-CLOSED        (err u107))
(define-constant ERR-VOTING-OPEN          (err u108))
(define-constant ERR-ALREADY-VOTED        (err u109))
(define-constant ERR-REVIEW-NOT-FOUND     (err u110))
(define-constant ERR-MILESTONE-NOT-FOUND  (err u111))
(define-constant ERR-INVALID-STATUS       (err u112))
(define-constant ERR-SELF-REVIEW          (err u113))
(define-constant ERR-PROPOSAL-EXPIRED     (err u114))
(define-constant ERR-NOT-FUNDED           (err u115))
(define-constant ERR-MILESTONE-LOCKED     (err u116))
(define-constant ERR-BAD-PARAM            (err u117))

;; Project statuses
(define-constant STATUS-PENDING    u0)
(define-constant STATUS-REVIEW     u1)
(define-constant STATUS-FUNDED     u2)
(define-constant STATUS-ACTIVE     u3)
(define-constant STATUS-COMPLETED  u4)
(define-constant STATUS-REJECTED   u5)
(define-constant STATUS-CANCELLED  u6)

;; Milestone statuses
(define-constant MILESTONE-PENDING   u0)
(define-constant MILESTONE-SUBMITTED u1)
(define-constant MILESTONE-APPROVED  u2)
(define-constant MILESTONE-REJECTED  u3)

;; Reviewer tiers
(define-constant TIER-JUNIOR   u1)
(define-constant TIER-SENIOR   u2)
(define-constant TIER-EXPERT   u3)

;; Governance parameters
(define-constant REVIEW-PERIOD-BLOCKS     u1440)  ;; ~10 days
(define-constant VOTING-PERIOD-BLOCKS     u720)   ;; ~5 days
(define-constant MIN-REVIEWS-REQUIRED     u3)
(define-constant QUORUM-THRESHOLD         u51)    ;; 51% of reviewer votes to approve
(define-constant MAX-FUNDING-REQUEST      u1000000000000) ;; 1M STX in micro-STX
(define-constant MIN-FUNDING-REQUEST      u1000000)       ;; 1 STX in micro-STX
(define-constant REVIEWER-REWARD-BASIS    u50)    ;; 0.5% of funded amount as reward pool
(define-constant MILESTONE-PENALTY-BASIS  u200)   ;; 2% penalty for missed milestones
(define-constant PLATFORM-FEE-BASIS       u100)   ;; 1% platform fee

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; Global counters
(define-data-var next-project-id uint u1)
(define-data-var next-review-id   uint u1)
(define-data-var treasury-balance uint u0)
(define-data-var total-funded     uint u0)
(define-data-var total-projects   uint u0)

;; Researchers
(define-map researchers
  { researcher: principal }
  {
    name:               (string-ascii 64),
    institution:        (string-ascii 128),
    field:              (string-ascii 64),
    reputation-score:   uint,
    projects-funded:    uint,
    projects-completed: uint,
    registered-at:      uint,
    is-active:          bool
  }
)

;; Reviewers (peer committee members)
(define-map reviewers
  { reviewer: principal }
  {
    name:           (string-ascii 64),
    specialization: (string-ascii 64),
    tier:           uint,
    reviews-done:   uint,
    total-earned:   uint,
    accuracy-score: uint,
    registered-at:  uint,
    is-active:      bool
  }
)

;; Research projects
(define-map projects
  { project-id: uint }
  {
    researcher:       principal,
    title:            (string-ascii 128),
    abstract:         (string-ascii 512),
    field:            (string-ascii 64),
    funding-goal:     uint,
    funding-received: uint,
    status:           uint,
    review-start:     uint,
    review-end:       uint,
    vote-start:       uint,
    vote-end:         uint,
    votes-for:        uint,
    votes-against:    uint,
    review-count:     uint,
    milestone-count:  uint,
    created-at:       uint,
    funded-at:        uint,
    completed-at:     uint
  }
)

;; Project milestones
(define-map milestones
  { project-id: uint, milestone-index: uint }
  {
    description:   (string-ascii 256),
    deliverable:   (string-ascii 256),
    payout-amount: uint,
    due-block:     uint,
    status:        uint,
    submitted-at:  uint,
    approved-at:   uint,
    votes-for:     uint,
    votes-against: uint
  }
)

;; Peer reviews
(define-map reviews
  { review-id: uint }
  {
    project-id:      uint,
    reviewer:        principal,
    score:           uint,   ;; 0-100
    technical-score: uint,   ;; 0-100
    impact-score:    uint,   ;; 0-100
    feasibility:     uint,   ;; 0-100
    recommendation:  bool,   ;; true = approve, false = reject
    submitted-at:    uint
  }
)

;; Track which reviewer reviewed which project
(define-map reviewer-project-map
  { reviewer: principal, project-id: uint }
  { review-id: uint }
)

;; Track which reviewer voted on which project
(define-map voter-project-map
  { voter: principal, project-id: uint }
  { voted: bool, vote: bool }
)

;; Track which reviewer voted on which milestone
(define-map voter-milestone-map
  { voter: principal, project-id: uint, milestone-index: uint }
  { voted: bool, vote: bool }
)

;; Reviewer rewards ledger
(define-map reviewer-rewards
  { reviewer: principal }
  { pending: uint, claimed: uint }
)

;; Researcher funding ledger
(define-map researcher-funding
  { researcher: principal, project-id: uint }
  { allocated: uint, released: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (basis-points (amount uint) (basis uint))
  (/ (* amount basis) u10000)
)

(define-private (is-researcher (addr principal))
  (match (map-get? researchers { researcher: addr })
    entry (get is-active entry)
    false
  )
)

(define-private (is-reviewer (addr principal))
  (match (map-get? reviewers { reviewer: addr })
    entry (get is-active entry)
    false
  )
)

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (project-exists (project-id uint))
  (is-some (map-get? projects { project-id: project-id }))
)

;; Calculate composite review score from individual dimensions
(define-private (composite-score (tech uint) (impact uint) (feasibility uint))
  (/ (+ tech impact feasibility) u3)
)

;; Check whether voting has reached quorum for a project
(define-private (has-quorum (votes-for uint) (votes-against uint))
  (let ((total (+ votes-for votes-against)))
    (if (is-eq total u0)
      false
      (>= (* votes-for u100) (* total QUORUM-THRESHOLD))
    )
  )
)

;; ============================================================
;; RESEARCHER REGISTRATION
;; ============================================================

(define-public (register-researcher
    (name        (string-ascii 64))
    (institution (string-ascii 128))
    (field       (string-ascii 64)))
  (begin
    (asserts! (not (is-researcher tx-sender)) ERR-ALREADY-REGISTERED)
    (asserts! (> (len name) u0)        ERR-BAD-PARAM)
    (asserts! (> (len institution) u0) ERR-BAD-PARAM)
    (asserts! (> (len field) u0)       ERR-BAD-PARAM)
    (map-set researchers
      { researcher: tx-sender }
      {
        name:               name,
        institution:        institution,
        field:              field,
        reputation-score:   u50,
        projects-funded:    u0,
        projects-completed: u0,
        registered-at:      stacks-block-height,
        is-active:          true
      }
    )
    (ok true)
  )
)

(define-public (update-researcher-profile
    (name        (string-ascii 64))
    (institution (string-ascii 128))
    (field       (string-ascii 64)))
  (let ((entry (unwrap! (map-get? researchers { researcher: tx-sender }) ERR-NOT-REGISTERED)))
    (asserts! (get is-active entry) ERR-NOT-REGISTERED)
    (asserts! (> (len name) u0) ERR-BAD-PARAM)
    (map-set researchers
      { researcher: tx-sender }
      (merge entry { name: name, institution: institution, field: field })
    )
    (ok true)
  )
)

;; ============================================================
;; REVIEWER REGISTRATION
;; ============================================================

(define-public (register-reviewer
    (name           (string-ascii 64))
    (specialization (string-ascii 64)))
  (begin
    (asserts! (not (is-reviewer tx-sender)) ERR-ALREADY-REGISTERED)
    (asserts! (> (len name) u0)           ERR-BAD-PARAM)
    (asserts! (> (len specialization) u0) ERR-BAD-PARAM)
    (map-set reviewers
      { reviewer: tx-sender }
      {
        name:           name,
        specialization: specialization,
        tier:           TIER-JUNIOR,
        reviews-done:   u0,
        total-earned:   u0,
        accuracy-score: u50,
        registered-at:  stacks-block-height,
        is-active:      true
      }
    )
    (map-set reviewer-rewards
      { reviewer: tx-sender }
      { pending: u0, claimed: u0 }
    )
    (ok true)
  )
)

;; Owner can promote reviewers to higher tiers based on track record
(define-public (set-reviewer-tier (reviewer principal) (tier uint))
  (let ((entry (unwrap! (map-get? reviewers { reviewer: reviewer }) ERR-NOT-REGISTERED)))
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= tier TIER-JUNIOR) (<= tier TIER-EXPERT)) ERR-BAD-PARAM)
    (map-set reviewers
      { reviewer: reviewer }
      (merge entry { tier: tier })
    )
    (ok true)
  )
)

;; ============================================================
;; PROJECT SUBMISSION
;; ============================================================

(define-public (submit-project
    (title           (string-ascii 128))
    (abstract        (string-ascii 512))
    (field           (string-ascii 64))
    (funding-goal    uint)
    (milestone-count uint))
  (let (
    (pid              (var-get next-project-id))
    (researcher-entry (unwrap! (map-get? researchers { researcher: tx-sender }) ERR-NOT-REGISTERED))
  )
    (asserts! (get is-active researcher-entry)      ERR-NOT-REGISTERED)
    (asserts! (> (len title) u0)                    ERR-BAD-PARAM)
    (asserts! (> (len abstract) u0)                 ERR-BAD-PARAM)
    (asserts! (>= funding-goal MIN-FUNDING-REQUEST) ERR-INVALID-AMOUNT)
    (asserts! (<= funding-goal MAX-FUNDING-REQUEST) ERR-INVALID-AMOUNT)
    (asserts! (and (>= milestone-count u1) (<= milestone-count u10)) ERR-BAD-PARAM)
    (map-set projects
      { project-id: pid }
      {
        researcher:       tx-sender,
        title:            title,
        abstract:         abstract,
        field:            field,
        funding-goal:     funding-goal,
        funding-received: u0,
        status:           STATUS-REVIEW,
        review-start:     stacks-block-height,
        review-end:       (+ stacks-block-height REVIEW-PERIOD-BLOCKS),
        vote-start:       u0,
        vote-end:         u0,
        votes-for:        u0,
        votes-against:    u0,
        review-count:     u0,
        milestone-count:  milestone-count,
        created-at:       stacks-block-height,
        funded-at:        u0,
        completed-at:     u0
      }
    )
    (var-set next-project-id (+ pid u1))
    (var-set total-projects (+ (var-get total-projects) u1))
    (ok pid)
  )
)

;; Add a milestone to a project (researcher only, while project is in review)
(define-public (add-milestone
    (project-id          uint)
    (milestone-index     uint)
    (description         (string-ascii 256))
    (deliverable         (string-ascii 256))
    (payout-amount       uint)
    (due-blocks-from-now uint))
  (let (
    (proj (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
  )
    (asserts! (is-eq (get researcher proj) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proj) STATUS-REVIEW)  ERR-INVALID-STATUS)
    (asserts! (< milestone-index (get milestone-count proj)) ERR-BAD-PARAM)
    (asserts! (> (len description) u0)   ERR-BAD-PARAM)
    (asserts! (> (len deliverable) u0)   ERR-BAD-PARAM)
    (asserts! (> payout-amount u0)       ERR-INVALID-AMOUNT)
    (asserts! (> due-blocks-from-now u0) ERR-BAD-PARAM)
    (map-set milestones
      { project-id: project-id, milestone-index: milestone-index }
      {
        description:   description,
        deliverable:   deliverable,
        payout-amount: payout-amount,
        due-block:     (+ stacks-block-height due-blocks-from-now),
        status:        MILESTONE-PENDING,
        submitted-at:  u0,
        approved-at:   u0,
        votes-for:     u0,
        votes-against: u0
      }
    )
    (ok true)
  )
)

;; ============================================================
;; PEER REVIEW
;; ============================================================

(define-public (submit-review
    (project-id      uint)
    (score           uint)
    (technical-score uint)
    (impact-score    uint)
    (feasibility     uint)
    (recommendation  bool))
  (let (
    (proj (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    (rid  (var-get next-review-id))
  )
    ;; Validations
    (asserts! (is-reviewer tx-sender)                        ERR-NOT-REGISTERED)
    (asserts! (is-eq (get status proj) STATUS-REVIEW)        ERR-VOTING-CLOSED)
    (asserts! (<= stacks-block-height (get review-end proj)) ERR-VOTING-CLOSED)
    (asserts! (not (is-eq (get researcher proj) tx-sender))  ERR-SELF-REVIEW)
    (asserts! (is-none (map-get? reviewer-project-map
                { reviewer: tx-sender, project-id: project-id })) ERR-ALREADY-VOTED)
    (asserts! (<= score u100)           ERR-BAD-PARAM)
    (asserts! (<= technical-score u100) ERR-BAD-PARAM)
    (asserts! (<= impact-score u100)    ERR-BAD-PARAM)
    (asserts! (<= feasibility u100)     ERR-BAD-PARAM)

    ;; Store review
    (map-set reviews
      { review-id: rid }
      {
        project-id:      project-id,
        reviewer:        tx-sender,
        score:           score,
        technical-score: technical-score,
        impact-score:    impact-score,
        feasibility:     feasibility,
        recommendation:  recommendation,
        submitted-at:    stacks-block-height
      }
    )
    (map-set reviewer-project-map
      { reviewer: tx-sender, project-id: project-id }
      { review-id: rid }
    )
    ;; Increment project review count
    (map-set projects
      { project-id: project-id }
      (merge proj { review-count: (+ (get review-count proj) u1) })
    )
    ;; Update reviewer stats
    (let ((rev-entry (unwrap! (map-get? reviewers { reviewer: tx-sender }) ERR-NOT-REGISTERED)))
      (map-set reviewers
        { reviewer: tx-sender }
        (merge rev-entry { reviews-done: (+ (get reviews-done rev-entry) u1) })
      )
    )
    (var-set next-review-id (+ rid u1))
    (ok rid)
  )
)

;; Transition project from review to community voting phase
(define-public (open-voting (project-id uint))
  (let ((proj (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND)))
    (asserts! (is-eq (get status proj) STATUS-REVIEW)       ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height (get review-end proj)) ERR-VOTING-OPEN)
    (asserts! (>= (get review-count proj) MIN-REVIEWS-REQUIRED) ERR-BAD-PARAM)
    (map-set projects
      { project-id: project-id }
      (merge proj {
        status:     STATUS-PENDING,
        vote-start: stacks-block-height,
        vote-end:   (+ stacks-block-height VOTING-PERIOD-BLOCKS)
      })
    )
    (ok true)
  )
)

;; ============================================================
;; GOVERNANCE VOTING
;; ============================================================

(define-public (vote-on-project (project-id uint) (vote bool))
  (let ((proj (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND)))
    (asserts! (is-reviewer tx-sender)                       ERR-NOT-REGISTERED)
    (asserts! (is-eq (get status proj) STATUS-PENDING)      ERR-VOTING-CLOSED)
    (asserts! (<= stacks-block-height (get vote-end proj))  ERR-VOTING-CLOSED)
    (asserts! (not (is-eq (get researcher proj) tx-sender)) ERR-SELF-REVIEW)
    (asserts! (is-none (map-get? voter-project-map
                { voter: tx-sender, project-id: project-id })) ERR-ALREADY-VOTED)

    (map-set voter-project-map
      { voter: tx-sender, project-id: project-id }
      { voted: true, vote: vote }
    )
    (if vote
      (map-set projects { project-id: project-id }
        (merge proj { votes-for: (+ (get votes-for proj) u1) }))
      (map-set projects { project-id: project-id }
        (merge proj { votes-against: (+ (get votes-against proj) u1) }))
    )
    (ok true)
  )
)

;; Finalize voting result - callable by anyone after voting period closes
(define-public (finalize-project-vote (project-id uint))
  (let ((proj (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND)))
    (asserts! (is-eq (get status proj) STATUS-PENDING)      ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height (get vote-end proj))   ERR-VOTING-OPEN)

    (let ((approved (has-quorum (get votes-for proj) (get votes-against proj))))
      (map-set projects
        { project-id: project-id }
        (merge proj {
          status: (if approved STATUS-FUNDED STATUS-REJECTED)
        })
      )
      (ok approved)
    )
  )
)

;; ============================================================
;; FUNDING CONTRIBUTIONS
;; ============================================================

;; Deposit STX into the shared research treasury
(define-public (fund-treasury (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (ok true)
  )
)

;; Allocate treasury funds to an approved project (owner-gated)
(define-public (allocate-funding (project-id uint))
  (let (
    (proj     (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    (goal     (get funding-goal proj))
    (fee      (basis-points goal PLATFORM-FEE-BASIS))
    (net      (- goal fee))
    (treasury (var-get treasury-balance))
  )
    (asserts! (is-contract-owner)                     ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proj) STATUS-FUNDED) ERR-INVALID-STATUS)
    (asserts! (>= treasury goal)                      ERR-INSUFFICIENT-FUNDS)

    ;; Deduct full goal from treasury (fee stays in contract)
    (var-set treasury-balance (- treasury goal))
    (var-set total-funded (+ (var-get total-funded) net))

    ;; Record net allocation for the researcher
    (map-set researcher-funding
      { researcher: (get researcher proj), project-id: project-id }
      { allocated: net, released: u0 }
    )

    ;; Activate the project
    (map-set projects
      { project-id: project-id }
      (merge proj {
        status:           STATUS-ACTIVE,
        funding-received: net,
        funded-at:        stacks-block-height
      })
    )

    ;; Increment researcher funded count
    (let ((res-entry (unwrap! (map-get? researchers { researcher: (get researcher proj) }) ERR-NOT-REGISTERED)))
      (map-set researchers
        { researcher: (get researcher proj) }
        (merge res-entry { projects-funded: (+ (get projects-funded res-entry) u1) })
      )
    )
    (ok net)
  )
)

;; ============================================================
;; MILESTONE MANAGEMENT
;; ============================================================

;; Researcher submits a completed milestone for peer review
(define-public (submit-milestone (project-id uint) (milestone-index uint))
  (let (
    (proj (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    (ms   (unwrap! (map-get? milestones { project-id: project-id, milestone-index: milestone-index }) ERR-MILESTONE-NOT-FOUND))
  )
    (asserts! (is-eq (get researcher proj) tx-sender)   ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proj) STATUS-ACTIVE)   ERR-INVALID-STATUS)
    (asserts! (is-eq (get status ms) MILESTONE-PENDING) ERR-MILESTONE-LOCKED)
    (map-set milestones
      { project-id: project-id, milestone-index: milestone-index }
      (merge ms { status: MILESTONE-SUBMITTED, submitted-at: stacks-block-height })
    )
    (ok true)
  )
)

;; Reviewer votes on whether a milestone deliverable is satisfactory
(define-public (vote-on-milestone (project-id uint) (milestone-index uint) (vote bool))
  (let (
    (proj (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    (ms   (unwrap! (map-get? milestones { project-id: project-id, milestone-index: milestone-index }) ERR-MILESTONE-NOT-FOUND))
  )
    (asserts! (is-reviewer tx-sender)                     ERR-NOT-REGISTERED)
    (asserts! (is-eq (get status proj) STATUS-ACTIVE)     ERR-INVALID-STATUS)
    (asserts! (is-eq (get status ms) MILESTONE-SUBMITTED) ERR-INVALID-STATUS)
    (asserts! (is-none (map-get? voter-milestone-map
                { voter: tx-sender, project-id: project-id, milestone-index: milestone-index }))
              ERR-ALREADY-VOTED)
    (map-set voter-milestone-map
      { voter: tx-sender, project-id: project-id, milestone-index: milestone-index }
      { voted: true, vote: vote }
    )
    (if vote
      (map-set milestones { project-id: project-id, milestone-index: milestone-index }
        (merge ms { votes-for: (+ (get votes-for ms) u1) }))
      (map-set milestones { project-id: project-id, milestone-index: milestone-index }
        (merge ms { votes-against: (+ (get votes-against ms) u1) }))
    )
    (ok true)
  )
)

;; Finalize milestone vote and release payout if approved
(define-public (finalize-milestone (project-id uint) (milestone-index uint))
  (let (
    (proj    (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    (ms      (unwrap! (map-get? milestones { project-id: project-id, milestone-index: milestone-index }) ERR-MILESTONE-NOT-FOUND))
    (funding (unwrap! (map-get? researcher-funding
                { researcher: (get researcher proj), project-id: project-id }) ERR-NOT-FUNDED))
  )
    (asserts! (is-contract-owner)                          ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proj) STATUS-ACTIVE)      ERR-INVALID-STATUS)
    (asserts! (is-eq (get status ms) MILESTONE-SUBMITTED)  ERR-INVALID-STATUS)

    (let (
      (approved   (has-quorum (get votes-for ms) (get votes-against ms)))
      (payout     (get payout-amount ms))
      (released   (get released funding))
      (researcher (get researcher proj))
    )
      (if approved
        (begin
          (try! (as-contract (stx-transfer? payout tx-sender researcher)))
          (map-set milestones
            { project-id: project-id, milestone-index: milestone-index }
            (merge ms { status: MILESTONE-APPROVED, approved-at: stacks-block-height })
          )
          (map-set researcher-funding
            { researcher: researcher, project-id: project-id }
            (merge funding { released: (+ released payout) })
          )
          (ok true)
        )
        (begin
          (map-set milestones
            { project-id: project-id, milestone-index: milestone-index }
            (merge ms { status: MILESTONE-REJECTED })
          )
          (ok false)
        )
      )
    )
  )
)

;; ============================================================
;; PROJECT COMPLETION
;; ============================================================

;; Owner marks a project completed after all milestones are done
(define-public (complete-project (project-id uint))
  (let (
    (proj       (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    (researcher (get researcher proj))
  )
    (asserts! (is-contract-owner)                     ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proj) STATUS-ACTIVE) ERR-INVALID-STATUS)
    (map-set projects
      { project-id: project-id }
      (merge proj { status: STATUS-COMPLETED, completed-at: stacks-block-height })
    )
    ;; Reward researcher reputation for successful completion
    (let ((res-entry (unwrap! (map-get? researchers { researcher: researcher }) ERR-NOT-REGISTERED)))
      (map-set researchers
        { researcher: researcher }
        (merge res-entry {
          reputation-score:   (+ (get reputation-score res-entry) u10),
          projects-completed: (+ (get projects-completed res-entry) u1)
        })
      )
    )
    (ok true)
  )
)

;; Researcher can cancel their own project while it is still in review or pending
(define-public (cancel-project (project-id uint))
  (let ((proj (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND)))
    (asserts! (is-eq (get researcher proj) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (or
                (is-eq (get status proj) STATUS-REVIEW)
                (is-eq (get status proj) STATUS-PENDING))
              ERR-INVALID-STATUS)
    (map-set projects
      { project-id: project-id }
      (merge proj { status: STATUS-CANCELLED })
    )
    (ok true)
  )
)

;; ============================================================
;; REVIEWER REWARDS
;; ============================================================

;; Owner credits a reviewer's reward balance (funded from platform fees)
(define-public (credit-reviewer-reward (reviewer principal) (amount uint))
  (let ((rewards (default-to { pending: u0, claimed: u0 }
                   (map-get? reviewer-rewards { reviewer: reviewer }))))
    (asserts! (is-contract-owner)    ERR-NOT-AUTHORIZED)
    (asserts! (is-reviewer reviewer) ERR-NOT-REGISTERED)
    (asserts! (> amount u0)          ERR-INVALID-AMOUNT)
    (map-set reviewer-rewards
      { reviewer: reviewer }
      (merge rewards { pending: (+ (get pending rewards) amount) })
    )
    (ok true)
  )
)

;; Reviewer withdraws their accumulated rewards
(define-public (claim-reviewer-reward)
  (let ((rewards (unwrap! (map-get? reviewer-rewards { reviewer: tx-sender }) ERR-NOT-REGISTERED)))
    (let ((pending (get pending rewards)))
      (asserts! (> pending u0) ERR-INSUFFICIENT-FUNDS)
      (try! (as-contract (stx-transfer? pending tx-sender tx-sender)))
      (map-set reviewer-rewards
        { reviewer: tx-sender }
        { pending: u0, claimed: (+ (get claimed rewards) pending) }
      )
      (let ((rev-entry (unwrap! (map-get? reviewers { reviewer: tx-sender }) ERR-NOT-REGISTERED)))
        (map-set reviewers
          { reviewer: tx-sender }
          (merge rev-entry { total-earned: (+ (get total-earned rev-entry) pending) })
        )
      )
      (ok pending)
    )
  )
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Deactivate a researcher who violated platform rules
(define-public (deactivate-researcher (researcher principal))
  (let ((entry (unwrap! (map-get? researchers { researcher: researcher }) ERR-NOT-REGISTERED)))
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set researchers
      { researcher: researcher }
      (merge entry { is-active: false })
    )
    (ok true)
  )
)

;; Deactivate a reviewer who violated platform rules
(define-public (deactivate-reviewer (reviewer principal))
  (let ((entry (unwrap! (map-get? reviewers { reviewer: reviewer }) ERR-NOT-REGISTERED)))
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set reviewers
      { reviewer: reviewer }
      (merge entry { is-active: false })
    )
    (ok true)
  )
)

;; Update a reviewer's accuracy score based on historical review quality
(define-public (update-reviewer-accuracy (reviewer principal) (accuracy uint))
  (let ((entry (unwrap! (map-get? reviewers { reviewer: reviewer }) ERR-NOT-REGISTERED)))
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (<= accuracy u100)  ERR-BAD-PARAM)
    (map-set reviewers
      { reviewer: reviewer }
      (merge entry { accuracy-score: accuracy })
    )
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

(define-read-only (get-milestone (project-id uint) (milestone-index uint))
  (map-get? milestones { project-id: project-id, milestone-index: milestone-index })
)

(define-read-only (get-review (review-id uint))
  (map-get? reviews { review-id: review-id })
)

(define-read-only (get-researcher (researcher principal))
  (map-get? researchers { researcher: researcher })
)

(define-read-only (get-reviewer (reviewer principal))
  (map-get? reviewers { reviewer: reviewer })
)

(define-read-only (get-reviewer-rewards (reviewer principal))
  (map-get? reviewer-rewards { reviewer: reviewer })
)

(define-read-only (get-researcher-funding (researcher principal) (project-id uint))
  (map-get? researcher-funding { researcher: researcher, project-id: project-id })
)

(define-read-only (get-reviewer-review-for-project (reviewer principal) (project-id uint))
  (map-get? reviewer-project-map { reviewer: reviewer, project-id: project-id })
)

(define-read-only (has-voted-on-project (voter principal) (project-id uint))
  (map-get? voter-project-map { voter: voter, project-id: project-id })
)

(define-read-only (has-voted-on-milestone (voter principal) (project-id uint) (milestone-index uint))
  (map-get? voter-milestone-map { voter: voter, project-id: project-id, milestone-index: milestone-index })
)

(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

(define-read-only (get-total-funded)
  (var-get total-funded)
)

(define-read-only (get-total-projects)
  (var-get total-projects)
)

(define-read-only (get-next-project-id)
  (var-get next-project-id)
)

(define-read-only (get-next-review-id)
  (var-get next-review-id)
)

(define-read-only (is-project-approved (project-id uint))
  (match (map-get? projects { project-id: project-id })
    proj (has-quorum (get votes-for proj) (get votes-against proj))
    false
  )
)

(define-read-only (is-review-period-active (project-id uint))
  (match (map-get? projects { project-id: project-id })
    proj (and
           (is-eq (get status proj) STATUS-REVIEW)
           (<= stacks-block-height (get review-end proj)))
    false
  )
)

(define-read-only (is-voting-period-active (project-id uint))
  (match (map-get? projects { project-id: project-id })
    proj (and
           (is-eq (get status proj) STATUS-PENDING)
           (<= stacks-block-height (get vote-end proj)))
    false
  )
)

(define-read-only (calculate-reviewer-reward (funding-amount uint))
  (basis-points funding-amount REVIEWER-REWARD-BASIS)
)

(define-read-only (calculate-platform-fee (funding-amount uint))
  (basis-points funding-amount PLATFORM-FEE-BASIS)
)
