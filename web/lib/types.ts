export type AiMode = "openai" | "ollama" | "gemini" | "fallback" | "fake" | "unavailable";
export type AiProviderPreference = "gemini" | "paid";

/** Gemini fallback chains, in the order they are tried. */
export type AiModels = {
  provider: "gemini";
  configured: boolean;
  decision: string[];
  generation: string[];
  decision_source: "env" | "default";
  generation_source: "env" | "default";
};
export type ExecutionTier = "repeatable" | "light_generative" | "deep_generative" | "needs_human" | "blocked_injection";

export type Health = {
  status: "ok" | "degraded";
  app: string;
  version: string;
  environment: string;
  checks: { database: string; ollama?: string };
  ai: {
    configured: boolean;
    mode: AiMode;
    local_model?: string;
    paid_model?: string | null;
    ollama_reachable?: boolean;
    local_llm_enabled?: boolean;
    gemini_configured?: boolean;
    free_provider?: "ollama" | "gemini" | null;
    free_model?: string | null;
    models?: AiModels;
    openai_configured?: boolean;
  };
  time: string;
};

export type Role = "manager" | "agent";

export type UserSummary = {
  id: number;
  name: string;
  role: Role;
  team: string;
  team_name: string;
  title: string | null;
  initials: string;
  open_tickets?: number;
};

export type Me = UserSummary & {
  email: string;
  ai_provider_preference: AiProviderPreference;
  ai_provider_label: string;
};

export type Channel = "email" | "web" | "chat" | "sms" | "whatsapp";
export type TicketStatus = "open" | "in_progress" | "pending" | "resolved";
export type Priority = "low" | "normal" | "high" | "urgent";

export type CodeName = { code: string; name: string };

export type CustomerSummary = {
  id: number;
  name: string;
  email: string;
  company: string | null;
  tier: "standard" | "pro" | "enterprise";
  city: string | null;
};

export type Macro = {
  id: number;
  name: string;
  description: string | null;
  actions: {
    status?: TicketStatus;
    priority?: Priority;
    assignee_id?: number;
    add_tags?: string[];
    reply?: string;
  };
};

export type SlaState = "none" | "ok" | "warning" | "breached" | "met";

export type TicketSla = {
  policy_id: number | null;
  policy_name: string | null;
  first_response_due_at: string | null;
  resolution_due_at: string | null;
  breached_at: string | null;
  state: SlaState;
};

export type CsatRating = { id: number; score: number; comment: string | null; created_at: string };

export type Meta = {
  products: CodeName[];
  categories: CodeName[];
  teams: CodeName[];
  users: UserSummary[];
  customers: CustomerSummary[];
  macros: Macro[];
  ai: {
    configured: boolean;
    mode: AiMode;
    model: string | null;
    local_model?: string;
    paid_model?: string;
    ollama_reachable?: boolean;
    local_llm_enabled?: boolean;
    gemini_configured?: boolean;
    free_provider?: "ollama" | "gemini" | null;
    free_model?: string | null;
    models?: AiModels;
    openai_configured?: boolean;
    decision_flow?: DecisionFlow;
    decision_chain?: DecisionProviderName[];
    product_label?: string;
    classifier_trained?: boolean;
  };
  decision_schema?: DecisionSchemaField[];
  departments?: { code: string; name: string; description: string | null; sla_minutes: number; legacy_team: string | null }[];
};

export type DecisionFlow = "legacy" | "shadow" | "new";
export type DecisionStrategy = "fallback" | "majority";
export type DecisionProviderName = "classifier" | "embedding" | "gemini" | "ollama" | "openai";
export type DecisionFieldName = "birim" | "cevaplayan" | "oncelik" | "risk" | "cevap_dokumanda_var_mi";
export type DecisionSchemaField = { field: DecisionFieldName; title: string; options: { value: string; label: string }[] };

export type DecisionAttempt = {
  provider: string;
  status: "ok" | "unavailable" | "error" | "quota" | "schema_invalid" | "low_confidence";
  model?: string;
  latency_ms?: number;
  cost_usd?: number;
  error?: string;
  retry?: number;
};

export type DraftOutput = {
  draft_reply: string;
  articles: ArticleRef[];
  grounded: boolean;
  kb_gap: boolean;
  draft_origin?: "model" | "kb_extractive" | "none";
  dropped_suggestions: string[];
};

/** One routing decision. provider + model always name what actually ran. */
export type TicketDecision = {
  id: number;
  ticket_id: number;
  flow: DecisionFlow;
  status: "auto" | "pending_review" | "approved" | "corrected" | "shadow";
  fields: Record<DecisionFieldName, string | null>;
  field_labels: Record<DecisionFieldName, string | null>;
  confidences: Partial<Record<DecisionFieldName, number>>;
  explanation: {
    kind?: "feature_weights" | "llm_constrained" | "embedding" | "majority_vote";
    /** Embedding classifier: the labeled past requests closest to this one. */
    similar_examples?: { text: string; birim: string; similarity: number }[];
    /** Majority vote: what each provider answered. */
    votes?: { provider: string; model: string | null; fields: Partial<Record<DecisionFieldName, string>> }[];
    /** Shadow mode: what the new flow would have done next to what the legacy flow did. */
    shadow?: {
      would: "insan_onayi" | "bot_yaniti" | "birime_atama";
      legacy: { priority?: string | null; category?: string | null; team?: string | null; auto_sent?: boolean; source?: string; model?: string | null };
      priority_match: boolean | null;
      legacy_sent_but_new_would_handoff: boolean;
    };
    top_terms?: { term: string; weight: number }[];
    distribution?: Record<string, number>;
    confidence_source?: string;
    forced_by_rules?: string[];
  };
  provider: DecisionProviderName | "majority" | null;
  model: string | null;
  latency_ms: number | null;
  tokens_in: number;
  tokens_out: number;
  cost_usd: number;
  attempts: DecisionAttempt[];
  rule_hits: { id: string; name: string; match?: string }[];
  handed_off: boolean;
  handoff_reasons: string[];
  original_fields: Partial<Record<DecisionFieldName, string | null>>;
  answer?: DocumentAnswer;
  reviewed_by_name: string | null;
  reviewed_at: string | null;
  draft_run: AgentRun<DraftOutput> | null;
  created_at: string;
  ticket?: {
    id: number;
    number: string;
    subject: string;
    channel: Channel;
    description: string;
    customer_name: string;
    priority: Priority;
    created_at: string;
  };
};

export type DecisionList = {
  decisions: TicketDecision[];
  meta: PageMeta;
  counts: Partial<Record<TicketDecision["status"], number>>;
  schema: DecisionSchemaField[];
  shadow_summary?: {
    total: number;
    would_handoff: number;
    would_bot: number;
    would_assign: number;
    legacy_auto_sent: number;
    legacy_sent_but_new_would_handoff: number;
    priority_compared: number;
    priority_match: number;
  } | null;
};

export type AiSettingsValues = {
  decision_flow: DecisionFlow;
  decision_chain: DecisionProviderName[];
  decision_strategy: DecisionStrategy;
  draft_chain: Exclude<DecisionProviderName, "classifier" | "embedding">[];
  min_confidence: number;
  bot_min_confidence: number;
  escalate_low_confidence: boolean;
  gemini_decision_model: string;
  gemini_draft_model: string;
  ollama_decision_model: string;
  product_label: string;
  auto_reply_enabled: boolean;
  auto_reply_min_confidence: number;
  auto_reply_max_per_ticket: number;
};

/** A passage of a product document, with the page(s) it came from. */
export type DocumentChunk = {
  id: number;
  document_id: number;
  document_title: string;
  short_title: string;
  product: string | null;
  page_number: number;
  page_end: number;
  section_title: string | null;
  citation: string;
  content: string;
};

export type ProductDocument = {
  id: number;
  title: string;
  short_title: string;
  product: string | null;
  product_name: string | null;
  doc_type: "manual" | "policy" | "catalog" | "other";
  doc_type_label: string;
  filename: string;
  byte_size: number;
  page_count: number;
  status: "published" | "draft";
  uploaded_by: string | null;
  chunk_count: number;
  created_at: string;
};

export type OrderStatus = "preparing" | "shipped" | "delivered" | "returned" | "cancelled";

export type Order = {
  id: number;
  /** e.g. "NF-2026-000123" */
  number: string;
  product: string | null;
  product_name: string | null;
  quantity: number;
  total: number;
  status: OrderStatus;
  /** Turkish, ready to show. */
  status_label: string;
  ordered_at: string;
  shipped_at: string | null;
  delivered_at: string | null;
  carrier: string | null;
  tracking_number: string | null;
  invoice_number: string | null;
  days_since_delivery: number | null;
  warranty_until: string | null;
  in_warranty: boolean | null;
};

/** A scoped, read-only lookup the bot ran on the customer's own records for a decision. */
export type RecordLookup = {
  tool: string;
  /** Human-readable description of the lookup. */
  query: string;
  /** Orders the bot judged relevant to the ticket. */
  matched: Order[];
  total_orders: number;
  note: string | null;
};

/** What the document-grounded answer line did: sent, or handed to a human and why. */
export type DocumentAnswer = {
  outcome?: "sent" | "handoff" | "draft" | "asked";
  /** What the bot understood, and the questions it asked the customer (outcome "asked"). */
  understood?: string | null;
  questions?: string[];
  /** Full verified reply text; present when the bot can answer (draft mode leaves it unsent). */
  reply_body?: string;
  /** The documents cover only part of the question. */
  partial?: boolean;
  reason_code?: string;
  reason?: string | null;
  question?: string;
  coverage?: { kapsam: "tam" | "kismen" | "hayir" | "other"; guven: number; eksik: string } | null;
  verification?: { destek: "evet" | "hayir" | "other"; guven: number; desteklenmeyen: string[] } | null;
  min_confidence?: number;
  checks?: { name: string; passed: boolean; detail: string }[];
  chunks?: DocumentChunk[];
  followup?: { reason: string; at: string };
  records?: RecordLookup;
};

export type AutomationMetrics = {
  enabled: boolean;
  target: number;
  min_confidence: number;
  decided: number;
  auto_answered: number;
  handed_off: number;
  in_progress?: number;
  auto_rate: number | null;
  handoff_rate: number | null;
  documents: number;
  undecided: number;
  reasons: { code: string; label: string; count: number }[];
  knowledge_gaps: {
    decision_id: number;
    ticket_id: number;
    ticket_number: string | null;
    subject: string | null;
    product: string | null;
    product_name: string | null;
    category: string | null;
    question: string | null;
    reason: string | null;
    reason_code: string;
    created_at: string;
  }[];
};

export type AiSettingsPayload = {
  settings: AiSettingsValues;
  options: { flows: DecisionFlow[]; strategies: DecisionStrategy[]; decision_providers: DecisionProviderName[]; draft_providers: DecisionProviderName[] };
  providers: { name: DecisionProviderName; available: boolean; reason: string | null; model: string | null; kind: string | null }[];
  classifier: { id: number; name: string; feature_type: string; trained_on: number; metrics: Record<string, number>; trained_at: string } | null;
  embedding: { identity: string; model: AiSettingsPayload["classifier"] };
  dataset: { split: string; source: string; count: number }[];
  keys: { gemini: boolean; openai: boolean };
};

export type AiModelLists = {
  gemini: {
    configured: boolean;
    error: string | null;
    models: { id: string; display_name: string | null; description: string; generate: boolean; embed: boolean; input_token_limit: number | null }[];
  };
  ollama: { reachable: boolean; base_url: string; models: { id: string; size_bytes: number | null }[] };
  openai: { configured: boolean; model: string };
};

export type TicketSummary = {
  id: number;
  number: string;
  subject: string;
  channel: Channel;
  status: TicketStatus;
  priority: Priority;
  category: string | null;
  category_name: string | null;
  product: string | null;
  product_name: string | null;
  customer: CustomerSummary;
  assignee: UserSummary | null;
  tags: string[];
  created_at: string;
  updated_at: string;
  resolved_at: string | null;
  first_response_at: string | null;
  /** Set while a bot answer waits for the customer; the ticket resolves itself at this time. */
  auto_resolve_at?: string | null;
  sla: TicketSla | null;
  merged_into_id: number | null;
  similarity?: number;
  link_kind?: "related" | "merged";
};

export type TicketMessage = {
  id: number;
  body: string;
  internal: boolean;
  author_type: "agent" | "customer" | "system";
  author_name: string;
  origin: "manual" | "ai_draft" | "knowledge" | "incident" | "ai_auto" | "ai_handoff" | "ai_question";
  created_at: string;
  /** Passages a bot answer was written from (empty for every other message). */
  sources?: MessageSource[];
};

export type MessageSource = {
  id: number;
  document_id: number;
  document_title: string;
  short_title: string;
  page_number: number;
  page_end: number;
  section_title: string | null;
  citation: string;
};

export type AuditEntry = {
  id: number;
  action: string;
  actor_name: string;
  target_type: string | null;
  target_id: number | null;
  metadata: Record<string, unknown>;
  created_at: string;
};

export type ArticleRef = { id: number; title: string; slug: string };

export type TriageOutput = {
  category: string | null;
  category_name: string | null;
  priority: Priority | null;
  team: string | null;
  team_name: string | null;
  assignee_id: number | null;
  assignee_name: string | null;
  reasoning: string;
  evidence: string[];
  articles: ArticleRef[];
  confidence: number;
  draft_reply: string;
  dropped_suggestions: string[];
  grounded?: boolean;
  kb_gap?: boolean;
  quality_flags?: string[];
};

export type ResolutionOutput = {
  troubleshooting_steps: string[];
  customer_reply: string;
  internal_escalation: { needed: boolean; team: string; summary: string };
  kb_gap: boolean;
  kb_article: { title: string; body: string; tags: string[] };
  ticket_actions: { ticket_number: string; action: "reply_and_pending" | "reply_and_resolve" | "link_only"; reason: string }[];
  articles: ArticleRef[];
  grounded?: boolean;
  quality_flags?: string[];
  product: string | null;
  agent_run_id?: number;
};

export type AgentRun<TOutput = Record<string, unknown>> = {
  id: number;
  agent_type: "triage" | "pattern_scan" | "resolution" | "reply_draft";
  status: "succeeded" | "failed" | "blocked_injection" | "needs_human";
  source: "openai" | "ollama" | "gemini" | "classifier" | "repeatable" | "fallback" | "fake" | "none";
  model: string | null;
  tokens_in: number;
  tokens_out: number;
  latency_ms: number | null;
  cost_usd: number;
  cost_is_estimate: boolean;
  output: TOutput;
  error_summary: string | null;
  provider_request_id: string | null;
  subject_type: string | null;
  subject_id: number | null;
  user_name: string | null;
  applied_at: string | null;
  created_at: string;
  execution_tier: ExecutionTier | null;
  decision_reason: string | null;
  can_execute: boolean;
  needs_human_reasons: string[];
  guard_status: "passed" | "blocked" | "skipped";
  guard_matches: { label: string; surface_index?: number; excerpt?: string }[];
};

export type IncidentStatus = "proposed" | "confirmed" | "resolved" | "dismissed";

export type IncidentSummary = {
  id: number;
  code: string;
  title: string;
  summary: string;
  status: IncidentStatus;
  severity: "low" | "medium" | "high" | "critical";
  confidence: number | null;
  product: string | null;
  product_name: string | null;
  ticket_count: number;
  affected_customers: number;
  has_resolution_plan: boolean;
  resolution_applied_at: string | null;
  created_at: string;
  confirmed_at: string | null;
  resolved_at: string | null;
  similarity?: number;
};

export type IncidentDetail = IncidentSummary & {
  suspected_root_cause: string | null;
  uncertainty: string | null;
  symptoms: string[];
  evidence: { ticket_number: string; observation: string }[];
  suggested_actions: string[];
  recommended_next_action: string | null;
  resolution_plan: Partial<ResolutionOutput>;
  resolution_note: string | null;
  confirmed_by: UserSummary | null;
  detected_by_run: AgentRun | null;
  tickets: (TicketSummary & { similarity: number | null })[];
};

export type TicketDetail = TicketSummary & {
  description: string;
  messages: TicketMessage[];
  articles: ArticleSummary[];
  incidents: IncidentSummary[];
  latest_triage: AgentRun<TriageOutput> | null;
  latest_resolution: AgentRun<ResolutionOutput> | null;
  latest_decision: TicketDecision | null;
  similar_tickets: (TicketSummary & { similarity: number })[];
  related_tickets: TicketSummary[];
  merged_tickets: TicketSummary[];
  incident_suggestions: IncidentSummary[];
  activity: AuditEntry[];
  csat: CsatRating | null;
  customer_history: { total_tickets: number; open_tickets: number };
  permissions: { can_manage: boolean };
  /** The customer's orders, newest first (max 10). */
  orders?: Order[];
};

export type PageMeta = { page: number; per_page: number; total: number; total_pages: number };

export type TicketList = {
  tickets: TicketSummary[];
  meta: PageMeta & { channel_counts: Partial<Record<Channel, number>> };
};

export type ArticleSummary = {
  id: number;
  title: string;
  slug: string;
  product: string | null;
  product_name: string | null;
  category: string | null;
  category_name: string | null;
  tags: string[];
  status: "draft" | "published";
  source: "manual" | "ai_draft";
  excerpt: string;
  updated_at: string;
  published_at: string | null;
};

export type ArticleDetail = ArticleSummary & {
  body: string;
  steps: string[];
  author: UserSummary | null;
  linked_tickets_count: number;
};

export type CustomerDetail = CustomerSummary & {
  since: string;
  products: CodeName[];
  stats: { total: number; open: number; resolved: number; by_channel: Partial<Record<Channel, number>> };
};

export type PendingAction = {
  kind: "triage_ready" | "incident_proposed" | "resolution_ready" | "kb_draft" | "needs_human";
  title: string;
  detail: string;
  href: string;
  created_at: string;
};

export type SecurityAlert = {
  kind: "blocked_injection";
  title: string;
  detail: string;
  href: string;
  created_at: string;
  agent_run_id: number;
};

export type Dashboard = {
  generated_at: string;
  synthetic_data: boolean;
  totals: { open: number; urgent_high: number; unassigned: number; resolved: number; resolved_last_7d: number; mine_open: number; sla_breached: number; csat_average: number | null };
  by_status: Record<TicketStatus, number>;
  by_channel: Record<Channel, number>;
  by_priority: Record<Priority, number>;
  automation?: AutomationMetrics;
  incidents: { proposed: number; confirmed: number; resolved: number; recent: IncidentSummary[] };
  agent_runs: AgentRun[];
  ai_cost_usd: number;
  security_alerts: SecurityAlert[];
  recent_activity: AuditEntry[];
  pending_actions: PendingAction[];
};

export type Reports = {
  generated_at: string;
  totals: { tickets: number; open: number; resolved: number; breached_open: number };
  first_reply: { average_minutes: number | null; count: number };
  resolution: { average_minutes: number | null; count: number };
  sla: { evaluated: number; met: number; breached: number; met_rate: number | null };
  csat: { average: number | null; count: number; distribution: Record<number, number> };
  by_channel: Record<Channel, { tickets: number; open: number; avg_first_reply_minutes: number | null; avg_resolution_minutes: number | null }>;
  by_agent: {
    user: UserSummary;
    open: number;
    resolved: number;
    avg_first_reply_minutes: number | null;
    avg_resolution_minutes: number | null;
    csat_average: number | null;
  }[];
  by_priority: Record<Priority, number>;
};

export type AgentRunList = {
  runs: AgentRun[];
  totals: { source: string; runs: number; tokens_in: number; tokens_out: number; cost_usd: number }[];
  by_agent: Partial<Record<AgentRun["agent_type"], number>>;
  failed: number;
  cost_is_estimate: boolean;
};

export type PatternScanResult = {
  groups_found: number;
  candidates_scanned: number;
  proposals: { incident: IncidentSummary; run: AgentRun; created: boolean }[];
};

/** A product as the product management screen sees it; `custom` ones were added by a manager and can be deleted. */
export type ManagedProduct = { code: string; name: string; custom: boolean; documents: number; tickets: number };
