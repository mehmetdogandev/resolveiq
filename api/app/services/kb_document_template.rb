# Authoring contract for product/material knowledge articles that ground AI replies.
# Articles that omit numbered diagnosis steps will not produce grounded customer drafts.
module KbDocumentTemplate
  REQUIRED_HEADINGS = [
    "Belirtiler",
    "Teşhis adımları",
    "Bilinen kök nedenler",
    "Söylenmeyecekler",
    "Eskalasyon"
  ].freeze

  AUTHORING_GUIDE = <<~MD.freeze
    Her ürün/SKU için yayında en az bir makale bulunmalı. Gövde markdown olmalı ve şunları içermeli:

    ## Belirtiler
    Ne zaman bu makale geçerli?

    ## Teşhis adımları
    Numaralı (1. 2. 3.) müşterinin güvenle uygulayabileceği kontroller.

    ## Bilinen kök nedenler
    Hipotez düzeyinde; kesin teşhis iddiası yok.

    ## Söylenmeyecekler
    Garanti/iade/ücret vaadi, cihazı sökmeyi önerme vb.

    ## Eskalasyon
    Ne zaman kalite/servis ekibine devredilmeli?
  MD

  module_function

  def prompt_policy
    <<~TXT.freeze
      Müşteri yanıtı (draft_reply / customer_reply) YALNIZCA verilen knowledge_articles gövdelerindeki
      numaralı/maddeli teşhis adımlarından türesin. En az 2 somut adım yaz.
      Yasak (ack-only): yalnızca "bildiriminizi aldık", "kaydı inceliyoruz", "en kısa sürede dönüş"
      gibi içeriksiz kalıplar. Garanti/iade/ücret sözü verme. Makalede yoksa uydurma; kb_gap belirt.
    TXT
  end
end
