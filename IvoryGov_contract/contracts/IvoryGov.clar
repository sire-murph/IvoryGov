;; title: IvoryGov
;; version: 1.0.0
;; summary: Decentralized governance for university senates, faculty councils, and student bodies
;; description: IvoryGov enables transparent, on-chain governance for academic institutions.
;;   Supports multiple councils (senate, faculty, student body), membership management,
;;   proposal creation, voting, and quorum-based resolution.

;; ============================================================
;; Constants
;; ============================================================

;; Contract deployer / superadmin
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_ALREADY_MEMBER (err u101))
(define-constant ERR_NOT_MEMBER (err u102))
(define-constant ERR_COUNCIL_EXISTS (err u103))
(define-constant ERR_COUNCIL_NOT_FOUND (err u104))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u105))
(define-constant ERR_ALREADY_VOTED (err u106))
(define-constant ERR_VOTING_CLOSED (err u107))
(define-constant ERR_VOTING_STILL_OPEN (err u108))
(define-constant ERR_INVALID_INPUT (err u109))
(define-constant ERR_ALREADY_FINALIZED (err u110))

;; Proposal status values
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_PASSED u2)
(define-constant STATUS_REJECTED u3)

;; ============================================================
;; Data Variables
;; ============================================================

;; Auto-incrementing IDs
(define-data-var next-council-id uint u1)
(define-data-var next-proposal-id uint u1)

;; ============================================================
;; Data Maps
;; ============================================================

;; Council registry: id -> council details
(define-map councils
  uint
  {
    name: (string-ascii 64),
    description: (string-ascii 256),
    admin: principal,
    member-count: uint,
    quorum-percent: uint,         ;; e.g. u50 = 50%
    created-at: uint
  }
)

;; Lookup council id by name (enforce unique names)
(define-map council-name-taken (string-ascii 64) uint)

;; Council membership: (council-id, member) -> info
(define-map members
  { council-id: uint, member: principal }
  { role: (string-ascii 32), joined-at: uint }
)

;; Proposals
(define-map proposals
  uint
  {
    council-id: uint,
    title: (string-ascii 128),
    description: (string-ascii 512),
    proposer: principal,
    status: uint,
    votes-for: uint,
    votes-against: uint,
    votes-abstain: uint,
    start-block: uint,
    end-block: uint
  }
)

;; Vote records: (proposal-id, voter) -> vote
;; vote: u1 = for, u2 = against, u3 = abstain
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: uint }
)

;; ============================================================
;; Private Functions
;; ============================================================

;; Check if caller is council admin
(define-private (is-council-admin (council-id uint) (caller principal))
  (match (map-get? councils council-id)
    council (is-eq (get admin council) caller)
    false
  )
)

;; Check if principal is a member of a council
(define-private (is-member (council-id uint) (who principal))
  (is-some (map-get? members { council-id: council-id, member: who }))
)

;; ============================================================
;; Public Functions - Council Management
;; ============================================================

;; Create a new council (anyone can create; creator becomes admin & first member)
(define-public (create-council
    (name (string-ascii 64))
    (description (string-ascii 256))
    (quorum-percent uint)
  )
  (let
    (
      (council-id (var-get next-council-id))
    )
    ;; Validate inputs
    (asserts! (> (len name) u0) ERR_INVALID_INPUT)
    (asserts! (and (>= quorum-percent u1) (<= quorum-percent u100)) ERR_INVALID_INPUT)
    (asserts! (is-none (map-get? council-name-taken name)) ERR_COUNCIL_EXISTS)

    ;; Store council
    (map-set councils council-id {
      name: name,
      description: description,
      admin: tx-sender,
      member-count: u1,
      quorum-percent: quorum-percent,
      created-at: stacks-block-height
    })
    (map-set council-name-taken name council-id)

    ;; Add creator as first member with "admin" role
    (map-set members
      { council-id: council-id, member: tx-sender }
      { role: "admin", joined-at: stacks-block-height }
    )

    ;; Increment ID counter
    (var-set next-council-id (+ council-id u1))
    (ok council-id)
  )
)

;; Add a member to a council (admin only)
(define-public (add-member (council-id uint) (new-member principal) (role (string-ascii 32)))
  (let
    (
      (council (unwrap! (map-get? councils council-id) ERR_COUNCIL_NOT_FOUND))
    )
    (asserts! (is-council-admin council-id tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (is-member council-id new-member)) ERR_ALREADY_MEMBER)

    (map-set members
      { council-id: council-id, member: new-member }
      { role: role, joined-at: stacks-block-height }
    )
    (map-set councils council-id
      (merge council { member-count: (+ (get member-count council) u1) })
    )
    (ok true)
  )
)

;; Remove a member from a council (admin only, cannot remove self)
(define-public (remove-member (council-id uint) (target principal))
  (let
    (
      (council (unwrap! (map-get? councils council-id) ERR_COUNCIL_NOT_FOUND))
    )
    (asserts! (is-council-admin council-id tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-member council-id target) ERR_NOT_MEMBER)
    (asserts! (not (is-eq target tx-sender)) ERR_INVALID_INPUT)

    (map-delete members { council-id: council-id, member: target })
    (map-set councils council-id
      (merge council { member-count: (- (get member-count council) u1) })
    )
    (ok true)
  )
)

;; Transfer council admin role to another member
(define-public (transfer-admin (council-id uint) (new-admin principal))
  (let
    (
      (council (unwrap! (map-get? councils council-id) ERR_COUNCIL_NOT_FOUND))
    )
    (asserts! (is-council-admin council-id tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-member council-id new-admin) ERR_NOT_MEMBER)

    (map-set councils council-id (merge council { admin: new-admin }))
    ;; Update roles
    (map-set members
      { council-id: council-id, member: new-admin }
      { role: "admin", joined-at: stacks-block-height }
    )
    (map-set members
      { council-id: council-id, member: tx-sender }
      { role: "member", joined-at: stacks-block-height }
    )
    (ok true)
  )
)

;; ============================================================
;; Public Functions - Proposal and Voting
;; ============================================================

;; Create a proposal (members only)
(define-public (create-proposal
    (council-id uint)
    (title (string-ascii 128))
    (description (string-ascii 512))
    (voting-duration uint)
  )
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (council (unwrap! (map-get? councils council-id) ERR_COUNCIL_NOT_FOUND))
    )
    (asserts! (is-member council-id tx-sender) ERR_NOT_MEMBER)
    (asserts! (> (len title) u0) ERR_INVALID_INPUT)
    (asserts! (>= voting-duration u1) ERR_INVALID_INPUT)

    (map-set proposals proposal-id {
      council-id: council-id,
      title: title,
      description: description,
      proposer: tx-sender,
      status: STATUS_ACTIVE,
      votes-for: u0,
      votes-against: u0,
      votes-abstain: u0,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height voting-duration)
    })

    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Cast a vote on an active proposal (members only, one vote per member)
;; vote-value: u1 = for, u2 = against, u3 = abstain
(define-public (cast-vote (proposal-id uint) (vote-value uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (council-id (get council-id proposal))
    )
    ;; Must be a council member
    (asserts! (is-member council-id tx-sender) ERR_NOT_MEMBER)
    ;; Proposal must be active
    (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_VOTING_CLOSED)
    ;; Voting window must still be open
    (asserts! (<= stacks-block-height (get end-block proposal)) ERR_VOTING_CLOSED)
    ;; Must not have already voted
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)
    ;; Vote value must be valid
    (asserts! (and (>= vote-value u1) (<= vote-value u3)) ERR_INVALID_INPUT)

    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote-value }
    )

    ;; Update tally
    (map-set proposals proposal-id
      (merge proposal {
        votes-for: (if (is-eq vote-value u1) (+ (get votes-for proposal) u1) (get votes-for proposal)),
        votes-against: (if (is-eq vote-value u2) (+ (get votes-against proposal) u1) (get votes-against proposal)),
        votes-abstain: (if (is-eq vote-value u3) (+ (get votes-abstain proposal) u1) (get votes-abstain proposal))
      })
    )
    (ok true)
  )
)

;; Finalize a proposal after voting period ends (anyone can call)
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (council (unwrap! (map-get? councils (get council-id proposal)) ERR_COUNCIL_NOT_FOUND))
      (total-votes (+ (get votes-for proposal) (+ (get votes-against proposal) (get votes-abstain proposal))))
      (member-count (get member-count council))
      (quorum-needed (/ (* member-count (get quorum-percent council)) u100))
      (quorum-met (>= total-votes (if (is-eq quorum-needed u0) u1 quorum-needed)))
      (passed (and quorum-met (> (get votes-for proposal) (get votes-against proposal))))
    )
    ;; Must still be active
    (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_ALREADY_FINALIZED)
    ;; Voting period must have ended
    (asserts! (> stacks-block-height (get end-block proposal)) ERR_VOTING_STILL_OPEN)

    ;; Update status
    (map-set proposals proposal-id
      (merge proposal {
        status: (if passed STATUS_PASSED STATUS_REJECTED)
      })
    )
    (ok passed)
  )
)

;; ============================================================
;; Read-Only Functions
;; ============================================================

;; Get council details
(define-read-only (get-council (council-id uint))
  (map-get? councils council-id)
)

;; Get member info
(define-read-only (get-member (council-id uint) (who principal))
  (map-get? members { council-id: council-id, member: who })
)

;; Check membership
(define-read-only (check-membership (council-id uint) (who principal))
  (is-member council-id who)
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get a voter's vote on a proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get current council count
(define-read-only (get-council-count)
  (- (var-get next-council-id) u1)
)

;; Get current proposal count
(define-read-only (get-proposal-count)
  (- (var-get next-proposal-id) u1)
)

;; Check if voting is still open for a proposal
(define-read-only (is-voting-open (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal (and
      (is-eq (get status proposal) STATUS_ACTIVE)
      (<= stacks-block-height (get end-block proposal))
    )
    false
  )
)
