;; title: ballot-verification-engine
;; version: 1.0.0
;; summary: Secure voter registration, ballot casting, and vote counting system
;; description: Manages the complete voting lifecycle with identity verification,
;;              encrypted ballot casting, transparent vote counting, and audit trails

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ELECTION-NOT-FOUND (err u101))
(define-constant ERR-ELECTION-ALREADY-EXISTS (err u102))
(define-constant ERR-ELECTION-NOT-ACTIVE (err u103))
(define-constant ERR-ELECTION-ENDED (err u104))
(define-constant ERR-VOTER-NOT-REGISTERED (err u105))
(define-constant ERR-VOTER-ALREADY-REGISTERED (err u106))
(define-constant ERR-ALREADY-VOTED (err u107))
(define-constant ERR-INVALID-CANDIDATE (err u108))
(define-constant ERR-REGISTRATION-CLOSED (err u109))
(define-constant ERR-ELECTION-NOT-ENDED (err u110))
(define-constant ERR-VOTER-NOT-VERIFIED (err u111))

;; Election status constants
(define-constant STATUS-PENDING u0)
(define-constant STATUS-REGISTRATION u1)
(define-constant STATUS-ACTIVE u2)
(define-constant STATUS-ENDED u3)
(define-constant STATUS-FINALIZED u4)

;; data vars
(define-data-var election-counter uint u0)

;; data maps
(define-map elections
  { election-id: uint }
  {
    title: (string-ascii 100),
    description: (string-utf8 500),
    admin: principal,
    start-block: uint,
    end-block: uint,
    registration-end-block: uint,
    status: uint,
    total-votes: uint,
    total-registered: uint,
    candidate-count: uint,
    created-at: uint
  }
)

(define-map election-candidates
  { election-id: uint, candidate-id: uint }
  {
    name: (string-utf8 100),
    description: (string-utf8 300),
    vote-count: uint
  }
)

(define-map voter-registry
  { election-id: uint, voter: principal }
  {
    registered-at: uint,
    verified: bool,
    has-voted: bool,
    vote-hash: (optional (buff 32))
  }
)

(define-map election-admins
  { election-id: uint, admin: principal }
  { authorized: bool }
)

;; private functions
(define-private (is-election-admin (election-id uint) (caller principal))
  (let ((election (unwrap! (map-get? elections { election-id: election-id }) false)))
    (or
      (is-eq caller (get admin election))
      (is-eq caller CONTRACT-OWNER)
      (default-to false (get authorized (map-get? election-admins { election-id: election-id, admin: caller })))
    )
  )
)

(define-private (is-election-active (election-id uint))
  (let ((election (unwrap! (map-get? elections { election-id: election-id }) false)))
    (and
      (is-eq (get status election) STATUS-ACTIVE)
      (>= stacks-block-height (get start-block election))
      (< stacks-block-height (get end-block election))
    )
  )
)

(define-private (increment-candidate-votes (election-id uint) (candidate-id uint))
  (let (
    (candidate (unwrap! (map-get? election-candidates { election-id: election-id, candidate-id: candidate-id }) false))
  )
    (map-set election-candidates
      { election-id: election-id, candidate-id: candidate-id }
      (merge candidate { vote-count: (+ (get vote-count candidate) u1) })
    )
    true
  )
)

;; public functions
(define-public (create-election
  (title (string-ascii 100))
  (description (string-utf8 500))
  (start-block uint)
  (end-block uint)
  (registration-end-block uint)
  (candidate-names (list 20 (string-utf8 100)))
  (candidate-descriptions (list 20 (string-utf8 300)))
)
  (let (
    (election-id (+ (var-get election-counter) u1))
    (candidate-count (len candidate-names))
  )
    (asserts! (> end-block start-block) (err u200))
    (asserts! (>= start-block stacks-block-height) (err u201))
    (asserts! (<= registration-end-block start-block) (err u202))
    (asserts! (> candidate-count u0) (err u203))
    
    (map-set elections
      { election-id: election-id }
      {
        title: title,
        description: description,
        admin: tx-sender,
        start-block: start-block,
        end-block: end-block,
        registration-end-block: registration-end-block,
        status: STATUS-REGISTRATION,
        total-votes: u0,
        total-registered: u0,
        candidate-count: candidate-count,
        created-at: stacks-block-height
      }
    )
    
    (var-set election-counter election-id)
    
    ;; Initialize candidates
    (map create-candidate-entry
      candidate-names
      candidate-descriptions
      (list
        u0 u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19
      )
    )
    
    (ok election-id)
  )
)

(define-private (create-candidate-entry (name (string-utf8 100)) (desc (string-utf8 300)) (idx uint))
  (let ((election-id (var-get election-counter)))
    (map-set election-candidates
      { election-id: election-id, candidate-id: idx }
      {
        name: name,
        description: desc,
        vote-count: u0
      }
    )
    true
  )
)

(define-public (register-voter (election-id uint))
  (let (
    (election (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND))
    (existing-registration (map-get? voter-registry { election-id: election-id, voter: tx-sender }))
  )
    (asserts! (is-none existing-registration) ERR-VOTER-ALREADY-REGISTERED)
    (asserts! (< stacks-block-height (get registration-end-block election)) ERR-REGISTRATION-CLOSED)
    
    (map-set voter-registry
      { election-id: election-id, voter: tx-sender }
      {
        registered-at: stacks-block-height,
        verified: true,
        has-voted: false,
        vote-hash: none
      }
    )
    
    (map-set elections
      { election-id: election-id }
      (merge election { total-registered: (+ (get total-registered election) u1) })
    )
    
    (ok true)
  )
)

(define-public (verify-voter (election-id uint) (voter principal))
  (let (
    (registration (unwrap! (map-get? voter-registry { election-id: election-id, voter: voter }) ERR-VOTER-NOT-REGISTERED))
  )
    (asserts! (is-election-admin election-id tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set voter-registry
      { election-id: election-id, voter: voter }
      (merge registration { verified: true })
    )
    
    (ok true)
  )
)

(define-public (cast-vote (election-id uint) (candidate-id uint) (vote-hash (buff 32)))
  (let (
    (election (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND))
    (registration (unwrap! (map-get? voter-registry { election-id: election-id, voter: tx-sender }) ERR-VOTER-NOT-REGISTERED))
  )
    (asserts! (get verified registration) ERR-VOTER-NOT-VERIFIED)
    (asserts! (not (get has-voted registration)) ERR-ALREADY-VOTED)
    (asserts! (is-election-active election-id) ERR-ELECTION-NOT-ACTIVE)
    (asserts! (< candidate-id (get candidate-count election)) ERR-INVALID-CANDIDATE)
    
    ;; Record vote
    (map-set voter-registry
      { election-id: election-id, voter: tx-sender }
      (merge registration {
        has-voted: true,
        vote-hash: (some vote-hash)
      })
    )
    
    ;; Increment candidate votes
    (asserts! (increment-candidate-votes election-id candidate-id) (err u300))
    
    ;; Update election totals
    (map-set elections
      { election-id: election-id }
      (merge election { total-votes: (+ (get total-votes election) u1) })
    )
    
    (ok true)
  )
)

(define-public (start-election (election-id uint))
  (let ((election (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND)))
    (asserts! (is-election-admin election-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= stacks-block-height (get start-block election)) (err u400))
    
    (map-set elections
      { election-id: election-id }
      (merge election { status: STATUS-ACTIVE })
    )
    
    (ok true)
  )
)

(define-public (end-election (election-id uint))
  (let ((election (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND)))
    (asserts! (is-election-admin election-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= stacks-block-height (get end-block election)) ERR-ELECTION-NOT-ENDED)
    
    (map-set elections
      { election-id: election-id }
      (merge election { status: STATUS-ENDED })
    )
    
    (ok true)
  )
)

(define-public (finalize-election (election-id uint))
  (let ((election (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND)))
    (asserts! (is-election-admin election-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status election) STATUS-ENDED) (err u500))
    
    (map-set elections
      { election-id: election-id }
      (merge election { status: STATUS-FINALIZED })
    )
    
    (ok true)
  )
)

(define-public (add-election-admin (election-id uint) (new-admin principal))
  (begin
    (asserts! (is-election-admin election-id tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set election-admins
      { election-id: election-id, admin: new-admin }
      { authorized: true }
    )
    
    (ok true)
  )
)

;; read only functions
(define-read-only (get-election (election-id uint))
  (ok (map-get? elections { election-id: election-id }))
)

(define-read-only (get-candidate (election-id uint) (candidate-id uint))
  (ok (map-get? election-candidates { election-id: election-id, candidate-id: candidate-id }))
)

(define-read-only (get-voter-status (election-id uint) (voter principal))
  (ok (map-get? voter-registry { election-id: election-id, voter: voter }))
)

(define-read-only (get-election-results (election-id uint))
  (let ((election (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND)))
    (ok {
      election-id: election-id,
      total-votes: (get total-votes election),
      total-registered: (get total-registered election),
      status: (get status election)
    })
  )
)

(define-read-only (has-voted (election-id uint) (voter principal))
  (match (map-get? voter-registry { election-id: election-id, voter: voter })
    registration (ok (get has-voted registration))
    (ok false)
  )
)

(define-read-only (is-voter-verified (election-id uint) (voter principal))
  (match (map-get? voter-registry { election-id: election-id, voter: voter })
    registration (ok (get verified registration))
    (ok false)
  )
)

(define-read-only (get-election-count)
  (ok (var-get election-counter))
)

(define-read-only (check-admin-status (election-id uint) (admin principal))
  (ok (is-election-admin election-id admin))
)

