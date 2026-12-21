import type { Tone } from "@/components/ui";
import type { AgentRun, Channel, IncidentStatus, Priority, TicketStatus } from "./types";

export const STATUS_LABEL: Record<TicketStatus, string> = {
  open: "Açık",
  in_progress: "İşlemde",
  pending: "Beklemede",
  resolved: "Çözüldü",
};

export const STATUS_TONE: Record<TicketStatus, Tone> = {
  open: "blue",
  in_progress: "teal",
  pending: "amber",
  resolved: "green",
};

export const PRIORITY_LABEL: Record<Priority, string> = {
  low: "Düşük",
  normal: "Normal",
  high: "Yüksek",
  urgent: "Acil",
};

export const PRIORITY_TONE: Record<Priority, Tone> = {
  low: "slate",
  normal: "slate",
  high: "amber",
  urgent: "red",
};

export const CHANNEL_LABEL: Record<Channel, string> = {
  email: "E-posta",
  web: "Web formu",
  chat: "Canlı sohbet",
  sms: "SMS",
  whatsapp: "WhatsApp",
};

export const INCIDENT_STATUS_LABEL: Record<IncidentStatus, string> = {
  proposed: "Önerildi (hipotez)",
  confirmed: "Onaylandı",
  resolved: "Çözüldü",
  dismissed: "Reddedildi",
};

export const INCIDENT_STATUS_TONE: Record<IncidentStatus, Tone> = {
  proposed: "violet",
  confirmed: "amber",
  resolved: "green",
  dismissed: "slate",
};

export const SEVERITY_LABEL = { low: "Düşük", medium: "Orta", high: "Yüksek", critical: "Kritik" } as const;

export const AGENT_LABEL: Record<AgentRun["agent_type"], string> = {
  triage: "Akıllı triage",
  pattern_scan: "Örüntü tespiti",
  resolution: "Çözüm ve önleme",
  reply_draft: "KB-temelli yanıt taslağı",
};

export const SOURCE_LABEL: Record<AgentRun["source"], string> = {
  openai: "OpenAI (ücretli)",
  ollama: "Yerel LLM (ücretsiz)",
  gemini: "Gemini (ücretsiz katman)",
  classifier: "Klasik sınıflandırıcı",
  repeatable: "Tekrarlanabilir (0 token)",
  fallback: "Fallback (LLM yok)",
  fake: "Test",
  none: "Yapılandırılmamış",
};

export const TIER_LABEL: Record<NonNullable<AgentRun["execution_tier"]>, string> = {
  repeatable: "Tekrarlanabilir",
  light_generative: "Hafif model",
  deep_generative: "Yoğun model",
  needs_human: "İnsan devri",
  blocked_injection: "Güvenlik engeli",
};

export const ACTION_LABEL: Record<string, string> = {
  "ticket.created": "ticket oluşturdu",
  "ticket.updated": "ticket'ı güncelledi",
  "ticket.resolved": "ticket'ı çözdü",
  "ticket.reopened": "ticket'ı yeniden açtı",
  "ticket.reply_sent": "yanıt gönderdi",
  "ticket.internal_note_added": "iç not ekledi",
  "ticket.article_linked": "makale bağladı",
  "ticket.article_unlinked": "makale bağlantısını kaldırdı",
  "ticket.macro_applied": "makro uyguladı",
  "ticket.bulk_updated": "toplu güncelledi",
  "ticket.merged": "ticket birleştirdi",
  "ticket.merged_into": "bu ticket'ı birleştirdi",
  "ticket.related_linked": "ilişkili ticket bağladı",
  "ticket.csat_recorded": "CSAT kaydetti",
  "ticket.triage_requested": "AI triage çalıştırdı",
  "ticket.triage_applied": "AI triage önerilerini uyguladı",
  "ticket.resolution_prepared": "AI çözüm taslağı hazırlattı",
  "ai.blocked_injection": "prompt injection engelledi",
  "ai.settings_updated": "AI sağlayıcı ayarlarını güncelledi",
  "ai.classifier_retrained": "sınıflandırıcıyı yeniden eğitti",
  "ticket.decision_made": "yönlendirme kararı aldırdı",
  "ticket.decision_applied": "yönlendirme kararını uyguladı",
  "ticket.decision_approved": "yönlendirme kararını onayladı",
  "ticket.decision_corrected": "yönlendirme kararını düzeltti",
  "ticket.triage_auto_replied": "KB-temelli yanıtı gönderdi",
  "user.ai_preference_updated": "AI model tercihini güncelledi",
  "incident.proposed": "olası olay önerdi (AI)",
  "incident.proposal_refreshed": "olay önerisini güncelledi (AI)",
  "incident.confirmed": "olayı onayladı",
  "incident.dismissed": "olayı reddetti",
  "incident.resolved": "olayı çözdü",
  "incident.ticket_linked": "olaya ticket bağladı",
  "incident.ticket_unlinked": "olaydan ticket çıkardı",
  "incident.resolution_prepared": "AI çözüm paketi hazırlattı",
  "incident.resolution_applied": "ortak yanıtı uyguladı",
  "article.created": "makale oluşturdu",
  "article.updated": "makaleyi güncelledi",
  "article.published": "makaleyi yayınladı",
  "article.unpublished": "makaleyi yayından kaldırdı",
  "session.login": "giriş yaptı",
  "ticket.auto_replied": "adına AI asistanı belgelerden otomatik yanıt gönderdi",
  "ticket.handed_to_human": "talebi insana devretti (bot yanıtlamadı)",
  "ticket.customer_replied": "müşteri yanıtını kaydetti",
  "ticket.auto_resolved": "talep, müşteri yanıt vermediği için otomatik çözüldü",
  "ticket.customer_confirmed": "müşteri çözüldüğünü onayladı",
  "document.uploaded": "belge yükledi",
  "ticket.bot_asked": "adına AI asistanı müşteriden eksik bilgiyi istedi",
  "ai.answer_pending": "bekleyen talepleri bota yanıtlattı",
  "document.deleted": "belge sildi",
  "document.status_changed": "belge durumunu değiştirdi",
};

export function actionLabel(action: string) {
  return ACTION_LABEL[action] ?? action;
}

/** What kind of component produced a decision. Shown next to the real model name. */
export const PROVIDER_LABEL: Record<string, string> = {
  classifier: "Klasik sınıflandırıcı (karar modeli)",
  embedding: "Embedding sınıflandırıcı (karar modeli)",
  majority: "Çoğunluk oyu",
  gemini: "Gemini (ücretsiz katman, şemayla kısıtlı)",
  ollama: "Yerel LLM · Ollama (şemayla kısıtlı)",
  openai: "OpenAI (ücretli, şemayla kısıtlı)",
};

export const ATTEMPT_STATUS_LABEL: Record<string, string> = {
  ok: "yanıt verdi",
  unavailable: "kullanılamıyor",
  error: "hata",
  quota: "kota aşıldı",
  schema_invalid: "şemaya uymadı",
  low_confidence: "düşük güven, sıradakine soruldu",
};

export const DECISION_STATUS_LABEL: Record<string, string> = {
  auto: "Otomatik uygulandı",
  pending_review: "İnsan onayı bekliyor",
  approved: "Onaylandı",
  corrected: "Düzeltildi",
  shadow: "Gölge (uygulanmadı)",
};

export const DECISION_STATUS_TONE: Record<string, Tone> = {
  auto: "green",
  pending_review: "amber",
  approved: "teal",
  corrected: "violet",
  shadow: "slate",
};
