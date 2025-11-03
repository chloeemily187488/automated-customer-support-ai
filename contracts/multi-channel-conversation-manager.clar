;; Multi-Channel Conversation Manager
;; Handles customer conversations across chat, email, phone, and social media
;; Maintains conversation context, sentiment analysis, and multi-language support

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-input (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-sentiment (err u105))

;; Channel types
(define-constant channel-chat u1)
(define-constant channel-email u2)
(define-constant channel-phone u3)
(define-constant channel-social u4)

;; Sentiment types
(define-constant sentiment-positive u1)
(define-constant sentiment-neutral u2)
(define-constant sentiment-negative u3)
(define-constant sentiment-frustrated u4)
(define-constant sentiment-angry u5)

;; Conversation status
(define-constant status-active u1)
(define-constant status-waiting u2)
(define-constant status-resolved u3)
(define-constant status-escalated u4)

;; Data Variables
(define-data-var conversation-counter uint u0)
(define-data-var message-counter uint u0)
(define-data-var total-conversations uint u0)
(define-data-var total-messages uint u0)

;; Data Maps

;; Store conversation metadata
(define-map conversations
    { conversation-id: uint }
    {
        customer-id: principal,
        channel-type: uint,
        status: uint,
        language-code: (string-ascii 5),
        created-at: uint,
        updated-at: uint,
        sentiment-score: uint,
        message-count: uint,
        is-escalated: bool
    }
)

;; Store individual messages
(define-map messages
    { message-id: uint }
    {
        conversation-id: uint,
        sender: principal,
        content-hash: (buff 32),
        timestamp: uint,
        is-ai-response: bool,
        sentiment: uint
    }
)

;; Track customer conversation history
(define-map customer-conversations
    { customer-id: principal }
    {
        conversation-ids: (list 100 uint),
        total-conversations: uint,
        last-interaction: uint
    }
)

;; Store customer profile data
(define-map customer-profiles
    { customer-id: principal }
    {
        name: (string-utf8 100),
        preferred-language: (string-ascii 5),
        preferred-channel: uint,
        satisfaction-score: uint,
        total-interactions: uint,
        created-at: uint
    }
)

;; Track channel statistics
(define-map channel-stats
    { channel-type: uint }
    {
        total-conversations: uint,
        active-conversations: uint,
        average-sentiment: uint,
        total-messages: uint
    }
)

;; Read-only functions

(define-read-only (get-conversation (conversation-id uint))
    (map-get? conversations { conversation-id: conversation-id })
)

(define-read-only (get-message (message-id uint))
    (map-get? messages { message-id: message-id })
)

(define-read-only (get-customer-profile (customer-id principal))
    (map-get? customer-profiles { customer-id: customer-id })
)

(define-read-only (get-customer-conversations (customer-id principal))
    (map-get? customer-conversations { customer-id: customer-id })
)

(define-read-only (get-channel-stats (channel-type uint))
    (map-get? channel-stats { channel-type: channel-type })
)

(define-read-only (get-conversation-count)
    (ok (var-get conversation-counter))
)

(define-read-only (get-message-count)
    (ok (var-get message-counter))
)

(define-read-only (get-total-conversations)
    (ok (var-get total-conversations))
)

(define-read-only (get-total-messages)
    (ok (var-get total-messages))
)

;; Public functions

;; Create a new customer profile
(define-public (create-customer-profile (name (string-utf8 100)) (preferred-language (string-ascii 5)) (preferred-channel uint))
    (let
        (
            (customer-id tx-sender)
        )
        (asserts! (is-none (map-get? customer-profiles { customer-id: customer-id })) err-already-exists)
        (asserts! (or (is-eq preferred-channel channel-chat)
                     (is-eq preferred-channel channel-email)
                     (is-eq preferred-channel channel-phone)
                     (is-eq preferred-channel channel-social)) err-invalid-input)
        (map-set customer-profiles
            { customer-id: customer-id }
            {
                name: name,
                preferred-language: preferred-language,
                preferred-channel: preferred-channel,
                satisfaction-score: u50,
                total-interactions: u0,
                created-at: stacks-block-height
            }
        )
        (ok customer-id)
    )
)

;; Start a new conversation
(define-public (start-conversation (channel-type uint) (language-code (string-ascii 5)))
    (let
        (
            (customer-id tx-sender)
            (new-conversation-id (+ (var-get conversation-counter) u1))
            (current-history (default-to 
                { conversation-ids: (list), total-conversations: u0, last-interaction: u0 }
                (map-get? customer-conversations { customer-id: customer-id })
            ))
        )
        (asserts! (or (is-eq channel-type channel-chat)
                     (is-eq channel-type channel-email)
                     (is-eq channel-type channel-phone)
                     (is-eq channel-type channel-social)) err-invalid-input)
        
        ;; Create conversation
        (map-set conversations
            { conversation-id: new-conversation-id }
            {
                customer-id: customer-id,
                channel-type: channel-type,
                status: status-active,
                language-code: language-code,
                created-at: stacks-block-height,
                updated-at: stacks-block-height,
                sentiment-score: sentiment-neutral,
                message-count: u0,
                is-escalated: false
            }
        )
        
        ;; Update customer conversation history
        (map-set customer-conversations
            { customer-id: customer-id }
            {
                conversation-ids: (unwrap-panic (as-max-len? (append (get conversation-ids current-history) new-conversation-id) u100)),
                total-conversations: (+ (get total-conversations current-history) u1),
                last-interaction: stacks-block-height
            }
        )
        
        ;; Update channel stats
        (let
            (
                (current-stats (default-to
                    { total-conversations: u0, active-conversations: u0, average-sentiment: sentiment-neutral, total-messages: u0 }
                    (map-get? channel-stats { channel-type: channel-type })
                ))
            )
            (map-set channel-stats
                { channel-type: channel-type }
                {
                    total-conversations: (+ (get total-conversations current-stats) u1),
                    active-conversations: (+ (get active-conversations current-stats) u1),
                    average-sentiment: (get average-sentiment current-stats),
                    total-messages: (get total-messages current-stats)
                }
            )
        )
        
        ;; Update counters
        (var-set conversation-counter new-conversation-id)
        (var-set total-conversations (+ (var-get total-conversations) u1))
        
        (ok new-conversation-id)
    )
)

;; Add a message to a conversation
(define-public (add-message (conversation-id uint) (content-hash (buff 32)) (is-ai-response bool) (sentiment uint))
    (let
        (
            (conversation (unwrap! (map-get? conversations { conversation-id: conversation-id }) err-not-found))
            (new-message-id (+ (var-get message-counter) u1))
            (sender tx-sender)
        )
        (asserts! (or (is-eq sender (get customer-id conversation)) (is-eq sender contract-owner)) err-unauthorized)
        (asserts! (is-eq (get status conversation) status-active) err-invalid-status)
        (asserts! (or (is-eq sentiment sentiment-positive)
                     (is-eq sentiment sentiment-neutral)
                     (is-eq sentiment sentiment-negative)
                     (is-eq sentiment sentiment-frustrated)
                     (is-eq sentiment sentiment-angry)) err-invalid-sentiment)
        
        ;; Create message
        (map-set messages
            { message-id: new-message-id }
            {
                conversation-id: conversation-id,
                sender: sender,
                content-hash: content-hash,
                timestamp: stacks-block-height,
                is-ai-response: is-ai-response,
                sentiment: sentiment
            }
        )
        
        ;; Update conversation
        (map-set conversations
            { conversation-id: conversation-id }
            (merge conversation {
                updated-at: stacks-block-height,
                sentiment-score: sentiment,
                message-count: (+ (get message-count conversation) u1)
            })
        )
        
        ;; Update channel stats
        (let
            (
                (channel-type (get channel-type conversation))
                (current-stats (unwrap-panic (map-get? channel-stats { channel-type: channel-type })))
            )
            (map-set channel-stats
                { channel-type: channel-type }
                (merge current-stats {
                    total-messages: (+ (get total-messages current-stats) u1)
                })
            )
        )
        
        ;; Update counters
        (var-set message-counter new-message-id)
        (var-set total-messages (+ (var-get total-messages) u1))
        
        (ok new-message-id)
    )
)

;; Update conversation status
(define-public (update-conversation-status (conversation-id uint) (new-status uint))
    (let
        (
            (conversation (unwrap! (map-get? conversations { conversation-id: conversation-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        (asserts! (or (is-eq new-status status-active)
                     (is-eq new-status status-waiting)
                     (is-eq new-status status-resolved)
                     (is-eq new-status status-escalated)) err-invalid-status)
        
        (map-set conversations
            { conversation-id: conversation-id }
            (merge conversation {
                status: new-status,
                updated-at: stacks-block-height
            })
        )
        
        ;; Update channel stats if resolving
        (if (is-eq new-status status-resolved)
            (let
                (
                    (channel-type (get channel-type conversation))
                    (current-stats (unwrap-panic (map-get? channel-stats { channel-type: channel-type })))
                )
                (map-set channel-stats
                    { channel-type: channel-type }
                    (merge current-stats {
                        active-conversations: (- (get active-conversations current-stats) u1)
                    })
                )
                (ok true)
            )
            (ok true)
        )
    )
)

;; Escalate conversation
(define-public (escalate-conversation (conversation-id uint))
    (let
        (
            (conversation (unwrap! (map-get? conversations { conversation-id: conversation-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        
        (map-set conversations
            { conversation-id: conversation-id }
            (merge conversation {
                status: status-escalated,
                is-escalated: true,
                updated-at: stacks-block-height
            })
        )
        
        (ok true)
    )
)

;; Update customer satisfaction score
(define-public (update-satisfaction-score (customer-id principal) (new-score uint))
    (let
        (
            (profile (unwrap! (map-get? customer-profiles { customer-id: customer-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        (asserts! (<= new-score u100) err-invalid-input)
        
        (map-set customer-profiles
            { customer-id: customer-id }
            (merge profile {
                satisfaction-score: new-score,
                total-interactions: (+ (get total-interactions profile) u1)
            })
        )
        
        (ok true)
    )
)


;; title: multi-channel-conversation-manager
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

