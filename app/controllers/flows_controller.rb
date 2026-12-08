# Funis: lista, criação a partir de modelos prontos, editor visual (ilha React em app/javascript/flows.jsx, que
# lê/salva a árvore em JSON), ligar/pausar e a lista de quem está ou passou pelo funil.
class FlowsController < ApplicationController
  include ClientScoped

  before_action :set_client
  before_action :require_client!
  before_action :set_flow, except: %i[index create]

  def index
    @flows = @client.flows.order(updated_at: :desc)
    @stats = @flows.to_h { |flow| [flow.id, Flows::Stats.new(flow).totals] }
    @old_cart_recovery = @client.automations.running.exists?(kind: :cart_recovery) &&
                         @flows.any? { |flow| flow.live? && flow.checkout_trigger? }
  end

  def create
    flow = Flow.from_preset(@client, params[:preset])
    redirect_to edit_flow_path(flow)
  end

  def edit
    @props = editor_props
  end

  def update
    @flow.assign_attributes(flow_params)
    if @flow.save
      render json: { ok: true, status: @flow.status, status_label: @flow.status_label }
    else
      render json: { errors: save_errors }, status: :unprocessable_entity
    end
  end

  def activate
    if @flow.activate!(include_existing: ActiveModel::Type::Boolean.new.cast(params[:include_existing]))
      render json: { ok: true, status: @flow.status, status_label: @flow.status_label }
    else
      render json: { errors: @flow.definition_errors }, status: :unprocessable_entity
    end
  end

  def pause
    @flow.pause!
    redirect_back_or_to flows_path, notice: "Funil \"#{@flow.name}\" pausado. Quem está nele fica parado até você ligar de novo."
  end

  def duplicate
    copy = @flow.duplicate!
    redirect_to edit_flow_path(copy), notice: 'Funil duplicado como rascunho.'
  end

  def destroy
    @flow.destroy!
    redirect_to flows_path, notice: "Funil \"#{@flow.name}\" excluído."
  end

  def runs
    @status = params[:status].presence_in(FlowRun::STATUSES.keys)
    scope = @flow.runs.includes(:deliveries).order(entered_at: :desc)
    scope = scope.where(status: @status) if @status
    if (term = params[:q].to_s.strip.first(80)).present?
      like = "%#{FlowRun.sanitize_sql_like(term)}%"
      scope = scope.where('flow_runs.name ILIKE :like OR flow_runs.email ILIKE :like OR flow_runs.phone ILIKE :like', like:)
    end
    @runs = scope.paginate(page: params[:page], per_page: 50)
    @definition = @flow.parsed_definition
    respond_to do |format|
      format.html
      format.json { render json: runs_json }
    end
  end

  private

  # Lista do painel "Pessoas" do editor.
  def runs_json
    counts = @flow.runs.group(:status).count
    {
      counts: { 'all' => counts.values.sum }.merge(FlowRun::STATUSES.keys.index_with { |status| counts.fetch(status, 0) }),
      next_page: @runs.next_page,
      runs: @runs.map do |run|
        by_status = run.deliveries.group_by(&:status).transform_values(&:size)
        {
          id: run.id, name: run.name, email: run.email, phone: run.phone, status: run.status, status_label: run.status_label,
          exit_reason: run.exit_reason, entered_at: run.entered_at&.iso8601, finished_at: run.finished_at&.iso8601,
          step_id: run.active? ? run.current_step_id : nil,
          step_label: run.active? ? FlowsHelper.step_label(@definition, run.current_step_id) : nil,
          next_run_at: run.active? && run.next_run_at&.future? ? run.next_run_at.iso8601 : nil,
          sent: by_status.fetch('sent', 0), failed: by_status['failed'].to_i + by_status['blocked'].to_i
        }
      end
    }
  end

  def require_client!
    redirect_to crm_path, alert: 'Nenhum cliente selecionado.' unless @client
  end

  def set_flow
    @flow = @client.flows.find(params[:id])
  end

  def flow_params
    raw = params.require(:flow)
    attrs = raw.permit(:name, :trigger_type, :exit_on_purchase, :test_email, :test_phone).to_h
    attrs[:definition] = raw[:definition] if raw.key?(:definition)
    if raw.key?(:trigger_config)
      config = raw[:trigger_config].permit(:segment_id, :wait_minutes)
      attrs[:trigger_config] = @flow.trigger_config.merge(
        'segment_id' => config[:segment_id].presence&.to_i,
        'wait_minutes' => config[:wait_minutes].presence&.to_i&.clamp(15, 7.days.in_minutes.to_i)
      ).compact
    end
    attrs
  end

  def save_errors
    steps = @flow.parsed_definition.errors(@client, trigger_type: @flow.trigger_type, strict: @flow.live?)
    others = @flow.errors.reject { |e| e.attribute == :definition }.map { |e| { step_id: nil, message: e.full_message } }
    steps + others
  end

  def editor_props
    {
      flow: @flow.slice(:id, :name, :status, :trigger_type, :trigger_config, :exit_on_purchase, :test_email, :test_phone,
                        :definition).merge(status_label: @flow.status_label, activated: @flow.activated_at.present?),
      options: {
        email_templates: @client.email_templates.order(:name).map { |t| { id: t.id, name: t.name } },
        whatsapp_templates: @client.whatsapp_templates.order(:label).map do |t|
          { id: t.id, label: t.label, approved: t.approved?, copy_code: t.copy_code_button_index.present?,
            cart_link: t.button_url.to_s.include?(WhatsappTemplate::VARIABLE) && !t.newsletter_button? }
        end,
        segments: @client.segments.order(:name).map { |s| { id: s.id, name: s.name, count: s.customers_count } },
        shopify: @client.shopify_configured?,
        whatsapp_ready: @client.whatsapp_cloud_configured?,
        email_ready: @client.ses_domain_verified?
      },
      stats: { steps: Flows::Stats.new(@flow).by_step, totals: Flows::Stats.new(@flow).totals },
      urls: {
        update: flow_path(@flow), activate: activate_flow_path(@flow), pause: pause_flow_path(@flow),
        runs: runs_flow_path(@flow), runs_json: runs_flow_path(@flow, format: :json), index: flows_path, email_templates: email_templates_path,
        whatsapp_templates: whatsapp_templates_path, segments: segments_path
      }
    }
  end
end
