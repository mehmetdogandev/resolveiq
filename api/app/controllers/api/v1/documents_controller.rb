module Api
  module V1
    # Product documents (PDF) the bot answers from. Everyone signed in can read
    # and open them; only managers upload, publish or remove.
    class DocumentsController < BaseController
      def index
        scope = ProductDocument.light.includes(:uploaded_by, :chunks).order(:doc_type, :title)
        scope = scope.where(product: params[:product] == "general" ? nil : params[:product]) if params[:product].present?
        scope = scope.where(status: params[:status]) if ProductDocument::STATUSES.include?(params[:status])
        render json: {
          documents: scope.map(&:as_api_json),
          doc_types: ProductDocument::DOC_TYPES,
          max_bytes: ProductDocument::MAX_BYTES,
          totals: { documents: ProductDocument.count, chunks: DocumentChunk.count }
        }
      end

      def show
        document = ProductDocument.light.find(params[:id])
        chunks = document.chunks.includes(:product_document)
        render json: { document: document.as_api_json, chunks: chunks.map(&:as_api_json) }
      end

      # The PDF itself. Browsers open a page directly with the #page=N fragment.
      def file
        document = ProductDocument.find(params[:id])
        disposition = params[:download].present? ? "attachment" : "inline"
        # The knowledge page previews the PDF in an iframe from the frontend origin.
        response.headers.delete("X-Frame-Options")
        response.headers["Content-Security-Policy"] = "frame-ancestors #{Rails.application.config.x.frontend_origins.join(' ')}"
        send_data document.data, type: "application/pdf", disposition: disposition, filename: document.filename
      end

      # Which passages would the bot see for this question? (transparency / debugging)
      def search
        hits = DocumentRetriever.search(params.require(:q), product: params[:product].presence, limit: 6)
        render json: { hits: hits.map { |hit| hit.chunk.as_api_json.merge(score: hit.score) } }
      end

      def create
        require_manager!
        upload = params.require(:file)
        raise ArgumentError, "Dosya yüklenmedi" unless upload.respond_to?(:read)
        raise ArgumentError, "Yalnızca PDF yüklenebilir (içerik tipi: #{upload.content_type})" unless upload.content_type.to_s == "application/pdf"
        raise ArgumentError, "Dosya 15 MB sınırını aşıyor" if upload.size > ProductDocument::MAX_BYTES

        product = params[:product].presence
        raise ArgumentError, "Bilinmeyen ürün" if product && !Catalog::PRODUCTS.key?(product)

        document, created = DocumentIngestor.call(
          bytes: upload.read, filename: upload.original_filename, title: params[:title].presence,
          short_title: params[:short_title].presence, product: product,
          doc_type: ProductDocument::DOC_TYPES.key?(params[:doc_type].to_s) ? params[:doc_type] : "other",
          uploaded_by: current_user
        )
        unless created
          return render_error("Bu dosya zaten yüklü: #{document.title}", status: :conflict, code: "duplicate_document")
        end

        audit!("document.uploaded", document, title: document.title, sha256: document.sha256, pages: document.page_count,
                                              chunks: document.chunks.count)
        render json: { document: ProductDocument.light.find(document.id).as_api_json }, status: :created
      rescue DocumentIngestor::Invalid => e
        render_error(e.message, status: :unprocessable_content, code: "invalid_document")
      end

      def update
        require_manager!
        document = ProductDocument.light.find(params[:id])
        status = params.require(:status).to_s
        raise ArgumentError, "status published ya da draft olmalı" unless ProductDocument::STATUSES.include?(status)

        document.update!(status: status)
        audit!("document.status_changed", document, status: status)
        render json: { document: document.as_api_json }
      end

      def destroy
        require_manager!
        document = ProductDocument.light.find(params[:id])
        audit!("document.deleted", document, title: document.title, sha256: document.sha256)
        document.destroy!
        head :no_content
      end
    end
  end
end
