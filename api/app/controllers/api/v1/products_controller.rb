module Api
  module V1
    # The product list (built-in + added by a manager) with how much each one is used.
    class ProductsController < BaseController
      before_action :require_manager!, only: %i[create destroy]

      def index
        render json: { products: rows }
      end

      def create
        attrs = params.require(:product).permit(:name, :code)
        name = attrs[:name].to_s.squish
        raise ArgumentError, "Ürün adı zorunlu" if name.blank?

        # The model code leads the product code (xr9_...), so it also reads well in lists.
        code = CustomProduct.code_for([ attrs[:code].to_s.squish.presence, name ].compact.join(" "))
        raise ArgumentError, "Ürün kodu üretilemedi; adı harf ya da rakam içermeli" if code.blank?
        raise ArgumentError, "Bu ürün zaten var" if Catalog::PRODUCTS.key?(code) || Catalog::PRODUCTS.values.any? { |n| n.casecmp?(name) }

        product = CustomProduct.create!(code: code, name: name, created_by: current_user)
        audit!("product.created", nil, code: product.code, name: product.name)
        render json: { product: rows.find { |r| r[:code] == product.code } }, status: :created
      end

      def destroy
        product = CustomProduct.find_by!(code: params[:id])
        if Ticket.where(product: product.code).exists? || ProductDocument.where(product: product.code).exists?
          raise ArgumentError, "Bu ürüne bağlı talep ya da belge var; önce onları kaldırın"
        end

        product.destroy!
        audit!("product.deleted", nil, code: product.code, name: product.name)
        head :no_content
      end

      private

      def rows
        documents = ProductDocument.where.not(product: nil).group(:product).count
        tickets = Ticket.where.not(product: nil).group(:product).count
        Catalog::PRODUCTS.map do |code, name|
          { code: code, name: name, custom: !Catalog::PRODUCTS.builtin?(code), documents: documents[code].to_i, tickets: tickets[code].to_i }
        end
      end
    end
  end
end
