;; Multi-Chain DAO Framework
;; A comprehensive governance system with cross-chain proposal management

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-proposal-not-found (err u103))
(define-constant err-already-voted (err u104))
(define-constant err-proposal-expired (err u105))
(define-constant err-proposal-executed (err u106))
(define-constant err-insufficient-votes (err u107))
(define-constant err-invalid-threshold (err u108))
(define-constant err-invalid-chain (err u109))
(define-constant err-invalid-input (err u110))
(define-constant max-voting-power u1000000)
(define-constant max-voting-period u10000)
(define-constant max-execution-delay u5000)

;; Data Variables
(define-data-var proposal-count uint u0)
(define-data-var member-count uint u0)
(define-data-var voting-period uint u1440)
(define-data-var quorum-threshold uint u51)
(define-data-var execution-delay uint u144)

;; Data Maps
(define-map members principal bool)
(define-map member-voting-power principal uint)
(define-map proposals
    uint
    {
        proposer: principal,
        title: (string-ascii 50),
        description: (string-ascii 500),
        target-chain: (string-ascii 20),
        vote-count-for: uint,
        vote-count-against: uint,
        start-block: uint,
        end-block: uint,
        executed: bool,
        execution-block: uint
    }
)
(define-map votes {proposal-id: uint, voter: principal} bool)
(define-map chain-bridges (string-ascii 20) {enabled: bool, bridge-address: (string-ascii 64)})
(define-map delegation {delegator: principal} {delegate: principal, power: uint})

;; Private validation functions
(define-private (is-valid-voting-power (power uint))
    (and (> power u0) (<= power max-voting-power))
)

(define-private (is-valid-period (period uint))
    (and (> period u0) (<= period max-voting-period))
)

(define-private (is-valid-delay (delay uint))
    (<= delay max-execution-delay)
)

(define-private (is-valid-string (str (string-ascii 500)))
    (> (len str) u0)
)

;; Read-only functions
(define-read-only (is-member (account principal))
    (default-to false (map-get? members account))
)

(define-read-only (get-voting-power (account principal))
    (default-to u0 (map-get? member-voting-power account))
)

(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
    (default-to false (map-get? votes {proposal-id: proposal-id, voter: voter}))
)

(define-read-only (get-member-count)
    (var-get member-count)
)

(define-read-only (get-proposal-count)
    (var-get proposal-count)
)

(define-read-only (calculate-quorum (total-votes uint))
    (/ (* total-votes (var-get quorum-threshold)) u100)
)

(define-read-only (is-proposal-passed (proposal-id uint))
    (match (get-proposal proposal-id)
        proposal
        (let
            (
                (total-votes (+ (get vote-count-for proposal) (get vote-count-against proposal)))
                (required-quorum (calculate-quorum (var-get member-count)))
            )
            (and
                (>= total-votes required-quorum)
                (> (get vote-count-for proposal) (get vote-count-against proposal))
            )
        )
        false
    )
)

(define-read-only (get-chain-bridge (chain (string-ascii 20)))
    (map-get? chain-bridges chain)
)

(define-read-only (get-delegation (delegator principal))
    (map-get? delegation {delegator: delegator})
)

;; Public functions - Membership Management
(define-public (add-member (new-member principal) (initial-power uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (not (is-member new-member)) err-already-member)
        (asserts! (is-valid-voting-power initial-power) err-invalid-input)
        (map-set members new-member true)
        (map-set member-voting-power new-member initial-power)
        (var-set member-count (+ (var-get member-count) u1))
        (ok true)
    )
)

(define-public (remove-member (member principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-member member) err-not-member)
        (map-delete members member)
        (map-delete member-voting-power member)
        (var-set member-count (- (var-get member-count) u1))
        (ok true)
    )
)

(define-public (update-voting-power (member principal) (new-power uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-member member) err-not-member)
        (asserts! (is-valid-voting-power new-power) err-invalid-input)
        (map-set member-voting-power member new-power)
        (ok true)
    )
)

;; Delegation functions
(define-public (delegate-vote (delegate principal) (power uint))
    (begin
        (asserts! (is-member tx-sender) err-not-member)
        (asserts! (is-member delegate) err-not-member)
        (asserts! (is-valid-voting-power power) err-invalid-input)
        (asserts! (<= power (get-voting-power tx-sender)) err-invalid-input)
        (map-set delegation {delegator: tx-sender} {delegate: delegate, power: power})
        (ok true)
    )
)

(define-public (revoke-delegation)
    (begin
        (asserts! (is-member tx-sender) err-not-member)
        (map-delete delegation {delegator: tx-sender})
        (ok true)
    )
)

;; Proposal Management
(define-public (create-proposal 
    (title (string-ascii 50))
    (description (string-ascii 500))
    (target-chain (string-ascii 20))
)
    (let
        (
            (proposal-id (+ (var-get proposal-count) u1))
            (start-block block-height)
            (end-block (+ block-height (var-get voting-period)))
        )
        (asserts! (is-member tx-sender) err-not-member)
        (asserts! (> (len title) u0) err-invalid-input)
        (asserts! (> (len description) u0) err-invalid-input)
        (asserts! (> (len target-chain) u0) err-invalid-input)
        (map-set proposals proposal-id {
            proposer: tx-sender,
            title: title,
            description: description,
            target-chain: target-chain,
            vote-count-for: u0,
            vote-count-against: u0,
            start-block: start-block,
            end-block: end-block,
            executed: false,
            execution-block: u0
        })
        (var-set proposal-count proposal-id)
        (ok proposal-id)
    )
)

(define-public (vote (proposal-id uint) (vote-for bool))
    (let
        (
            (proposal (unwrap! (get-proposal proposal-id) err-proposal-not-found))
            (voter-power (get-voting-power tx-sender))
        )
        (asserts! (is-member tx-sender) err-not-member)
        (asserts! (not (has-voted proposal-id tx-sender)) err-already-voted)
        (asserts! (<= block-height (get end-block proposal)) err-proposal-expired)
        (map-set votes {proposal-id: proposal-id, voter: tx-sender} true)
        (if vote-for
            (map-set proposals proposal-id (merge proposal {vote-count-for: (+ (get vote-count-for proposal) voter-power)}))
            (map-set proposals proposal-id (merge proposal {vote-count-against: (+ (get vote-count-against proposal) voter-power)}))
        )
        (ok true)
    )
)

(define-public (execute-proposal (proposal-id uint))
    (let
        (
            (proposal (unwrap! (get-proposal proposal-id) err-proposal-not-found))
        )
        (asserts! (> block-height (get end-block proposal)) err-proposal-expired)
        (asserts! (>= block-height (+ (get end-block proposal) (var-get execution-delay))) err-insufficient-votes)
        (asserts! (not (get executed proposal)) err-proposal-executed)
        (asserts! (is-proposal-passed proposal-id) err-insufficient-votes)
        (map-set proposals proposal-id (merge proposal {executed: true, execution-block: block-height}))
        (ok true)
    )
)

;; Chain Bridge Management
(define-public (register-chain-bridge (chain (string-ascii 20)) (bridge-address (string-ascii 64)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> (len chain) u0) err-invalid-input)
        (asserts! (> (len bridge-address) u0) err-invalid-input)
        (map-set chain-bridges chain {enabled: true, bridge-address: bridge-address})
        (ok true)
    )
)

(define-public (toggle-chain-bridge (chain (string-ascii 20)))
    (let
        (
            (bridge (unwrap! (get-chain-bridge chain) err-invalid-chain))
            (current-status (get enabled bridge))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> (len chain) u0) err-invalid-input)
        (map-set chain-bridges chain {enabled: (not current-status), bridge-address: (get bridge-address bridge)})
        (ok true)
    )
)

;; Governance Parameter Updates
(define-public (update-voting-period (new-period uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-valid-period new-period) err-invalid-input)
        (var-set voting-period new-period)
        (ok true)
    )
)

(define-public (update-quorum-threshold (new-threshold uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (and (> new-threshold u0) (<= new-threshold u100)) err-invalid-threshold)
        (var-set quorum-threshold new-threshold)
        (ok true)
    )
)

(define-public (update-execution-delay (new-delay uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-valid-delay new-delay) err-invalid-input)
        (var-set execution-delay new-delay)
        (ok true)
    )
)

;; Emergency functions
(define-public (cancel-proposal (proposal-id uint))
    (let
        (
            (proposal (unwrap! (get-proposal proposal-id) err-proposal-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get proposer proposal))) err-owner-only)
        (asserts! (not (get executed proposal)) err-proposal-executed)
        (map-set proposals proposal-id (merge proposal {end-block: block-height}))
        (ok true)
    )
)