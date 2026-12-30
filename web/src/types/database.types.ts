export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.4"
  }
  public: {
    Tables: {
      app_release_versions: {
        Row: {
          backend_updated_at: string
          backend_version: string
          frontend_updated_at: string
          frontend_version: string
          id: number
        }
        ComputedFields: never
        Insert: {
          backend_updated_at?: string
          backend_version?: string
          frontend_updated_at?: string
          frontend_version?: string
          id?: number
        }
        Update: {
          backend_updated_at?: string
          backend_version?: string
          frontend_updated_at?: string
          frontend_version?: string
          id?: number
        }
        Relationships: []
      }
      batch_code_items: {
        Row: {
          barcode: string | null
          batch_id: string | null
          created_at: string
          expire_date: string | null
          id: number
          is_arrived: boolean
          list_id: number
          manufacturing_date: string | null
          product_code: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          barcode?: string | null
          batch_id?: string | null
          created_at?: string
          expire_date?: string | null
          id?: number
          is_arrived?: boolean
          list_id: number
          manufacturing_date?: string | null
          product_code?: string | null
          updated_at?: string
        }
        Update: {
          barcode?: string | null
          batch_id?: string | null
          created_at?: string
          expire_date?: string | null
          id?: number
          is_arrived?: boolean
          list_id?: number
          manufacturing_date?: string | null
          product_code?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "batch_code_items_list_id_fkey"
            columns: ["list_id"]
            isOneToOne: false
            referencedRelation: "batch_code_lists"
            referencedColumns: ["id"]
          },
        ]
      }
      batch_code_lists: {
        Row: {
          created_at: string
          id: number
          shipment_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          shipment_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          shipment_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "batch_code_lists_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "batch_code_lists_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
        ]
      }
      bd_banks: {
        Row: {
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_system: boolean
          name: string
          sort_order: number
          swift_code: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          name: string
          sort_order?: number
          swift_code?: string | null
          updated_at?: string
        }
        Update: {
          code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          name?: string
          sort_order?: number
          swift_code?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      bill_brand_terms: {
        Row: {
          body_html: string
          created_at: string
          id: number
          invoice_brand_id: number
          kind: Database["public"]["Enums"]["bill_brand_term_kind"]
          sort_order: number
          tenant_id: number
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          body_html?: string
          created_at?: string
          id?: number
          invoice_brand_id: number
          kind?: Database["public"]["Enums"]["bill_brand_term_kind"]
          sort_order?: number
          tenant_id: number
          title: string
          updated_at?: string
        }
        Update: {
          body_html?: string
          created_at?: string
          id?: number
          invoice_brand_id?: number
          kind?: Database["public"]["Enums"]["bill_brand_term_kind"]
          sort_order?: number
          tenant_id?: number
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "bill_brand_terms_invoice_brand_id_fkey"
            columns: ["invoice_brand_id"]
            isOneToOne: false
            referencedRelation: "invoice_brands"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bill_brand_terms_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      bill_settlements: {
        Row: {
          allocated_books_amount: number
          allocated_txn_amount: number
          allocator_id: number
          allocator_kind: string
          bill_id: number
          books_rate_at_alloc: number | null
          created_at: string
          fx_realized_books_delta: number | null
          id: number
          pay_allocation_id: number | null
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          allocated_books_amount: number
          allocated_txn_amount?: number
          allocator_id: number
          allocator_kind: string
          bill_id: number
          books_rate_at_alloc?: number | null
          created_at?: string
          fx_realized_books_delta?: number | null
          id?: never
          pay_allocation_id?: number | null
          tenant_id: number
        }
        Update: {
          allocated_books_amount?: number
          allocated_txn_amount?: number
          allocator_id?: number
          allocator_kind?: string
          bill_id?: number
          books_rate_at_alloc?: number | null
          created_at?: string
          fx_realized_books_delta?: number | null
          id?: never
          pay_allocation_id?: number | null
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "bill_settlements_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bill_settlements_pay_allocation_id_fkey"
            columns: ["pay_allocation_id"]
            isOneToOne: false
            referencedRelation: "pay_allocations"
            referencedColumns: ["id"]
          },
        ]
      }
      books_exchange_rates: {
        Row: {
          base_currency_code: string
          created_at: string
          id: number
          quote_currency_code: string
          rate: number
          rate_date: string
          source: string
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          base_currency_code?: string
          created_at?: string
          id?: never
          quote_currency_code: string
          rate: number
          rate_date?: string
          source?: string
          tenant_id: number
        }
        Update: {
          base_currency_code?: string
          created_at?: string
          id?: never
          quote_currency_code?: string
          rate?: number
          rate_date?: string
          source?: string
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "books_exchange_rates_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      cargo_companies: {
        Row: {
          address: string | null
          code: string
          created_at: string
          email: string | null
          id: number
          is_active: boolean
          is_default: boolean
          name: string
          notes: string | null
          phone: string | null
          tenant_id: number | null
          updated_at: string
          wallet_entity_id: number | null
        }
        ComputedFields: never
        Insert: {
          address?: string | null
          code: string
          created_at?: string
          email?: string | null
          id?: number
          is_active?: boolean
          is_default?: boolean
          name: string
          notes?: string | null
          phone?: string | null
          tenant_id?: number | null
          updated_at?: string
          wallet_entity_id?: number | null
        }
        Update: {
          address?: string | null
          code?: string
          created_at?: string
          email?: string | null
          id?: number
          is_active?: boolean
          is_default?: boolean
          name?: string
          notes?: string | null
          phone?: string | null
          tenant_id?: number | null
          updated_at?: string
          wallet_entity_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "cargo_companies_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      cashbook_accounts: {
        Row: {
          account_class: Database["public"]["Enums"]["cashbook_account_class"]
          available_balance: number
          created_at: string
          currency_code: string
          default_cashbook_point_id: number | null
          default_cashbook_point_pot_id: number | null
          entity_id: number
          entity_type: string
          id: number
          locked_balance: number
          pending_balance: number
          profile_id: number | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          account_class?: Database["public"]["Enums"]["cashbook_account_class"]
          available_balance?: number
          created_at?: string
          currency_code?: string
          default_cashbook_point_id?: number | null
          default_cashbook_point_pot_id?: number | null
          entity_id: number
          entity_type: string
          id?: never
          locked_balance?: number
          pending_balance?: number
          profile_id?: number | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          account_class?: Database["public"]["Enums"]["cashbook_account_class"]
          available_balance?: number
          created_at?: string
          currency_code?: string
          default_cashbook_point_id?: number | null
          default_cashbook_point_pot_id?: number | null
          entity_id?: number
          entity_type?: string
          id?: never
          locked_balance?: number
          pending_balance?: number
          profile_id?: number | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "wallet_accounts_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      cashbook_entries: {
        Row: {
          amount: number
          balance_after: number
          base_amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          created_at: string
          currency_code: string
          entity_id: number
          entity_type: string
          exchange_rate: number
          id: string
          metadata: NonNullable<Json>
          operating_tenant_id: number
          quote_currency_code: string
          rate_date: string | null
          source_id: string | null
          source_type: string
          tenant_id: number
          type: string
          _undo_wallet_ledger_row_before_delete: undefined | null
        }
        ComputedFields: "_undo_wallet_ledger_row_before_delete"
        Insert: {
          amount: number
          balance_after: number
          base_amount: number
          cashbook_point_id?: number | null
          cashbook_point_pot_id?: number | null
          created_at?: string
          currency_code?: string
          entity_id: number
          entity_type: string
          exchange_rate?: number
          id?: string
          metadata?: NonNullable<Json>
          operating_tenant_id: number
          quote_currency_code?: string
          rate_date?: string | null
          source_id?: string | null
          source_type: string
          tenant_id: number
          type: string
        }
        Update: {
          amount?: number
          balance_after?: number
          base_amount?: number
          cashbook_point_id?: number | null
          cashbook_point_pot_id?: number | null
          created_at?: string
          currency_code?: string
          entity_id?: number
          entity_type?: string
          exchange_rate?: number
          id?: string
          metadata?: NonNullable<Json>
          operating_tenant_id?: number
          quote_currency_code?: string
          rate_date?: string | null
          source_id?: string | null
          source_type?: string
          tenant_id?: number
          type?: string
        }
        Relationships: [
          {
            foreignKeyName: "universal_wallet_ledger_operating_tenant_id_fkey"
            columns: ["operating_tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "universal_wallet_ledger_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      catalog_refresh_log: {
        Row: {
          duration_seconds: number | null
          event_kind: string
          file_name: string | null
          id: number
          products_updated: number | null
          ran_at: string
          source: string
          source_url: string | null
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          duration_seconds?: number | null
          event_kind: string
          file_name?: string | null
          id?: number
          products_updated?: number | null
          ran_at?: string
          source: string
          source_url?: string | null
          tenant_id: number
        }
        Update: {
          duration_seconds?: number | null
          event_kind?: string
          file_name?: string | null
          id?: number
          products_updated?: number | null
          ran_at?: string
          source?: string
          source_url?: string | null
          tenant_id?: number
        }
        Relationships: []
      }
      comments: {
        Row: {
          body: string
          created_at: string
          created_by: string
          deleted_at: string | null
          entity_id: string
          entity_type: string
          id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          body: string
          created_at?: string
          created_by?: string
          deleted_at?: string | null
          entity_id: string
          entity_type: string
          id?: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          body?: string
          created_at?: string
          created_by?: string
          deleted_at?: string | null
          entity_id?: string
          entity_type?: string
          id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "comments_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      costing_file_items: {
        Row: {
          assigned_shipment_id: number | null
          auxiliary_price_gbp: number | null
          cargo_rate: number | null
          cargo_rate_is_manual: boolean
          color: string | null
          costing_file_id: number
          costing_price_bdt: number | null
          costing_price_gbp: number | null
          created_at: string
          created_by_email: string
          customer_profit_rate: number | null
          delivery_price_gbp: number | null
          extra_information_1: string | null
          extra_information_2: string | null
          id: number
          image_url: string | null
          item_price_gbp: number | null
          item_type: string | null
          name: string | null
          offer_price_bdt: number | null
          offer_price_override_bdt: number | null
          package_weight: number | null
          price_in_web_gbp: number | null
          product_weight: number | null
          quantity: number
          size: string | null
          status: Database["public"]["Enums"]["costing_file_item_status"]
          updated_at: string
          website_url: string
        }
        ComputedFields: never
        Insert: {
          assigned_shipment_id?: number | null
          auxiliary_price_gbp?: number | null
          cargo_rate?: number | null
          cargo_rate_is_manual?: boolean
          color?: string | null
          costing_file_id: number
          costing_price_bdt?: number | null
          costing_price_gbp?: number | null
          created_at?: string
          created_by_email?: string
          customer_profit_rate?: number | null
          delivery_price_gbp?: number | null
          extra_information_1?: string | null
          extra_information_2?: string | null
          id?: number
          image_url?: string | null
          item_price_gbp?: number | null
          item_type?: string | null
          name?: string | null
          offer_price_bdt?: number | null
          offer_price_override_bdt?: number | null
          package_weight?: number | null
          price_in_web_gbp?: number | null
          product_weight?: number | null
          quantity: number
          size?: string | null
          status?: Database["public"]["Enums"]["costing_file_item_status"]
          updated_at?: string
          website_url: string
        }
        Update: {
          assigned_shipment_id?: number | null
          auxiliary_price_gbp?: number | null
          cargo_rate?: number | null
          cargo_rate_is_manual?: boolean
          color?: string | null
          costing_file_id?: number
          costing_price_bdt?: number | null
          costing_price_gbp?: number | null
          created_at?: string
          created_by_email?: string
          customer_profit_rate?: number | null
          delivery_price_gbp?: number | null
          extra_information_1?: string | null
          extra_information_2?: string | null
          id?: number
          image_url?: string | null
          item_price_gbp?: number | null
          item_type?: string | null
          name?: string | null
          offer_price_bdt?: number | null
          offer_price_override_bdt?: number | null
          package_weight?: number | null
          price_in_web_gbp?: number | null
          product_weight?: number | null
          quantity?: number
          size?: string | null
          status?: Database["public"]["Enums"]["costing_file_item_status"]
          updated_at?: string
          website_url?: string
        }
        Relationships: [
          {
            foreignKeyName: "costing_file_items_assigned_shipment_id_fkey"
            columns: ["assigned_shipment_id"]
            isOneToOne: false
            referencedRelation: "shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "costing_file_items_costing_file_id_fkey"
            columns: ["costing_file_id"]
            isOneToOne: false
            referencedRelation: "costing_files"
            referencedColumns: ["id"]
          },
        ]
      }
      costing_file_viewers: {
        Row: {
          costing_file_id: number
          created_at: string
          created_by_email: string
          id: number
          membership_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          costing_file_id: number
          created_at?: string
          created_by_email?: string
          id?: number
          membership_id: number
          updated_at?: string
        }
        Update: {
          costing_file_id?: number
          created_at?: string
          created_by_email?: string
          id?: number
          membership_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "costing_file_viewers_costing_file_id_fkey"
            columns: ["costing_file_id"]
            isOneToOne: false
            referencedRelation: "costing_files"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "costing_file_viewers_membership_id_fkey"
            columns: ["membership_id"]
            isOneToOne: false
            referencedRelation: "memberships"
            referencedColumns: ["id"]
          },
        ]
      }
      costing_files: {
        Row: {
          admin_profit_rate: number | null
          cargo_rate_1kg: number | null
          cargo_rate_2kg: number | null
          conversion_rate: number | null
          created_at: string
          created_by_email: string
          customer_group_id: number
          default_shipment_id: number | null
          id: number
          market: string | null
          name: string
          status: Database["public"]["Enums"]["costing_file_status"]
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          admin_profit_rate?: number | null
          cargo_rate_1kg?: number | null
          cargo_rate_2kg?: number | null
          conversion_rate?: number | null
          created_at?: string
          created_by_email?: string
          customer_group_id: number
          default_shipment_id?: number | null
          id?: number
          market?: string | null
          name: string
          status?: Database["public"]["Enums"]["costing_file_status"]
          tenant_id: number
          updated_at?: string
        }
        Update: {
          admin_profit_rate?: number | null
          cargo_rate_1kg?: number | null
          cargo_rate_2kg?: number | null
          conversion_rate?: number | null
          created_at?: string
          created_by_email?: string
          customer_group_id?: number
          default_shipment_id?: number | null
          id?: number
          market?: string | null
          name?: string
          status?: Database["public"]["Enums"]["costing_file_status"]
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "costing_files_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "costing_files_default_shipment_id_fkey"
            columns: ["default_shipment_id"]
            isOneToOne: false
            referencedRelation: "shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "costing_files_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      courier_remittance_batches: {
        Row: {
          allocated_amount: number
          bank_trx_id: string | null
          batch_no: string
          courier_charges_amount: number
          courier_service_id: string
          created_at: string
          created_by: string | null
          gross_cod_amount: number
          id: number
          net_deposited_amount: number
          note: string | null
          payment_date: string
          posted_at: string | null
          posted_by: string | null
          status: string
          tenant_id: number
          updated_at: string
          variance_amount: number
        }
        ComputedFields: never
        Insert: {
          allocated_amount?: number
          bank_trx_id?: string | null
          batch_no: string
          courier_charges_amount?: number
          courier_service_id: string
          created_at?: string
          created_by?: string | null
          gross_cod_amount?: number
          id?: never
          net_deposited_amount?: number
          note?: string | null
          payment_date?: string
          posted_at?: string | null
          posted_by?: string | null
          status?: string
          tenant_id: number
          updated_at?: string
          variance_amount?: number
        }
        Update: {
          allocated_amount?: number
          bank_trx_id?: string | null
          batch_no?: string
          courier_charges_amount?: number
          courier_service_id?: string
          created_at?: string
          created_by?: string | null
          gross_cod_amount?: number
          id?: never
          net_deposited_amount?: number
          note?: string | null
          payment_date?: string
          posted_at?: string | null
          posted_by?: string | null
          status?: string
          tenant_id?: number
          updated_at?: string
          variance_amount?: number
        }
        Relationships: [
          {
            foreignKeyName: "courier_remittance_batches_courier_service_id_fkey"
            columns: ["courier_service_id"]
            isOneToOne: false
            referencedRelation: "courier_services"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "courier_remittance_batches_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      courier_remittance_items: {
        Row: {
          awb_number: string | null
          batch_id: number
          cod_collected_amount: number
          courier_charge_amount: number
          created_at: string
          error_message: string | null
          global_invoice_id: number | null
          id: number
          net_remitted_amount: number
          shop_order_id: number | null
          status: string
          tenant_id: number
          tracking_number: string | null
        }
        ComputedFields: never
        Insert: {
          awb_number?: string | null
          batch_id: number
          cod_collected_amount?: number
          courier_charge_amount?: number
          created_at?: string
          error_message?: string | null
          global_invoice_id?: number | null
          id?: never
          net_remitted_amount?: number
          shop_order_id?: number | null
          status?: string
          tenant_id: number
          tracking_number?: string | null
        }
        Update: {
          awb_number?: string | null
          batch_id?: number
          cod_collected_amount?: number
          courier_charge_amount?: number
          created_at?: string
          error_message?: string | null
          global_invoice_id?: number | null
          id?: never
          net_remitted_amount?: number
          shop_order_id?: number | null
          status?: string
          tenant_id?: number
          tracking_number?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "courier_remittance_items_batch_id_fkey"
            columns: ["batch_id"]
            isOneToOne: false
            referencedRelation: "courier_remittance_batches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "courier_remittance_items_shop_order_id_fkey"
            columns: ["shop_order_id"]
            isOneToOne: false
            referencedRelation: "shop_orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "courier_remittance_items_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      courier_services: {
        Row: {
          cod_fee_flat_amount: number | null
          cod_fee_mode: string
          cod_fee_notes: string | null
          cod_fee_percent: number | null
          code: string
          created_at: string
          deduct_cod_from_margin_default: boolean
          delivery_attempt_count: number
          hub_hold_days: number
          id: string
          inside_dhaka_fee: number
          inside_dhaka_return_fee: number | null
          is_active: boolean
          name: string
          notes: string | null
          open_box_default_allowed: boolean
          outside_dhaka_fee: number
          outside_dhaka_return_fee: number | null
          return_fee_mode: string
          return_fee_percent: number | null
          tenant_id: number | null
          tracking_url_template: string | null
          updated_at: string
          wallet_entity_id: number
        }
        ComputedFields: never
        Insert: {
          cod_fee_flat_amount?: number | null
          cod_fee_mode?: string
          cod_fee_notes?: string | null
          cod_fee_percent?: number | null
          code: string
          created_at?: string
          deduct_cod_from_margin_default?: boolean
          delivery_attempt_count?: number
          hub_hold_days?: number
          id?: string
          inside_dhaka_fee?: number
          inside_dhaka_return_fee?: number | null
          is_active?: boolean
          name: string
          notes?: string | null
          open_box_default_allowed?: boolean
          outside_dhaka_fee?: number
          outside_dhaka_return_fee?: number | null
          return_fee_mode?: string
          return_fee_percent?: number | null
          tenant_id?: number | null
          tracking_url_template?: string | null
          updated_at?: string
          wallet_entity_id?: number
        }
        Update: {
          cod_fee_flat_amount?: number | null
          cod_fee_mode?: string
          cod_fee_notes?: string | null
          cod_fee_percent?: number | null
          code?: string
          created_at?: string
          deduct_cod_from_margin_default?: boolean
          delivery_attempt_count?: number
          hub_hold_days?: number
          id?: string
          inside_dhaka_fee?: number
          inside_dhaka_return_fee?: number | null
          is_active?: boolean
          name?: string
          notes?: string | null
          open_box_default_allowed?: boolean
          outside_dhaka_fee?: number
          outside_dhaka_return_fee?: number | null
          return_fee_mode?: string
          return_fee_percent?: number | null
          tenant_id?: number | null
          tracking_url_template?: string | null
          updated_at?: string
          wallet_entity_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "courier_services_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_demand_bucket_items: {
        Row: {
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          name: string
          note: string | null
          popped_at: string | null
          popped_into_id: number | null
          popped_into_type: string | null
          product_code: string | null
          product_id: number
          profile_id: number
          quantity: number
          source_id: number | null
          source_type: Database["public"]["Enums"]["demand_bucket_source_type"]
          status: Database["public"]["Enums"]["demand_bucket_status"]
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          barcode?: string | null
          created_at?: string
          id?: never
          image_url?: string | null
          name: string
          note?: string | null
          popped_at?: string | null
          popped_into_id?: number | null
          popped_into_type?: string | null
          product_code?: string | null
          product_id: number
          profile_id: number
          quantity?: number
          source_id?: number | null
          source_type: Database["public"]["Enums"]["demand_bucket_source_type"]
          status?: Database["public"]["Enums"]["demand_bucket_status"]
          tenant_id: number
          updated_at?: string
        }
        Update: {
          barcode?: string | null
          created_at?: string
          id?: never
          image_url?: string | null
          name?: string
          note?: string | null
          popped_at?: string | null
          popped_into_id?: number | null
          popped_into_type?: string | null
          product_code?: string | null
          product_id?: number
          profile_id?: number
          quantity?: number
          source_id?: number | null
          source_type?: Database["public"]["Enums"]["demand_bucket_source_type"]
          status?: Database["public"]["Enums"]["demand_bucket_status"]
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_demand_bucket_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_demand_bucket_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_demand_bucket_items_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_group_member_grants: {
        Row: {
          action: string
          created_at: string
          customer_group_member_id: number
          effect: string
          id: number
          module_key: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          action: string
          created_at?: string
          customer_group_member_id: number
          effect: string
          id?: number
          module_key: string
          updated_at?: string
        }
        Update: {
          action?: string
          created_at?: string
          customer_group_member_id?: number
          effect?: string
          id?: number
          module_key?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_group_member_grants_customer_group_member_id_fkey"
            columns: ["customer_group_member_id"]
            isOneToOne: false
            referencedRelation: "customer_group_members"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_group_member_grants_module_key_fkey"
            columns: ["module_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
        ]
      }
      customer_group_members: {
        Row: {
          added_by: number | null
          created_at: string
          customer_group_id: number
          email: string
          id: number
          is_active: boolean
          name: string
          role: Database["public"]["Enums"]["customer_group_role"]
          tenant_role_id: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          added_by?: number | null
          created_at?: string
          customer_group_id: number
          email: string
          id?: number
          is_active?: boolean
          name: string
          role: Database["public"]["Enums"]["customer_group_role"]
          tenant_role_id?: number | null
          updated_at?: string
        }
        Update: {
          added_by?: number | null
          created_at?: string
          customer_group_id?: number
          email?: string
          id?: number
          is_active?: boolean
          name?: string
          role?: Database["public"]["Enums"]["customer_group_role"]
          tenant_role_id?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_group_members_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_group_members_tenant_role_id_fkey"
            columns: ["tenant_role_id"]
            isOneToOne: false
            referencedRelation: "tenant_roles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_group_shop_profiles: {
        Row: {
          created_at: string
          customer_group_id: number
          default_can_add_to_cart: boolean
          default_can_browse: boolean
          default_can_negotiate: boolean
          default_can_place_order: boolean
          default_can_see_buy_price: boolean
          default_can_see_resell_minimum_price: boolean
          default_can_see_sell_price: boolean
          default_can_set_dropship_price: boolean
          default_can_view_quantity: boolean
          id: number
          is_active: boolean
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_group_id: number
          default_can_add_to_cart?: boolean
          default_can_browse?: boolean
          default_can_negotiate?: boolean
          default_can_place_order?: boolean
          default_can_see_buy_price?: boolean
          default_can_see_resell_minimum_price?: boolean
          default_can_see_sell_price?: boolean
          default_can_set_dropship_price?: boolean
          default_can_view_quantity?: boolean
          id?: never
          is_active?: boolean
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          customer_group_id?: number
          default_can_add_to_cart?: boolean
          default_can_browse?: boolean
          default_can_negotiate?: boolean
          default_can_place_order?: boolean
          default_can_see_buy_price?: boolean
          default_can_see_resell_minimum_price?: boolean
          default_can_see_sell_price?: boolean
          default_can_set_dropship_price?: boolean
          default_can_view_quantity?: boolean
          id?: never
          is_active?: boolean
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_group_shop_profiles_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_group_shop_profiles_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_groups: {
        Row: {
          accent_color: string | null
          created_at: string
          deleted_at: string | null
          id: number
          is_active: boolean
          name: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          accent_color?: string | null
          created_at?: string
          deleted_at?: string | null
          id?: number
          is_active?: boolean
          name: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          accent_color?: string | null
          created_at?: string
          deleted_at?: string | null
          id?: number
          is_active?: boolean
          name?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_groups_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_order_backlog_items: {
        Row: {
          backlog_status: string
          created_at: string
          fulfilled_quantity: number
          id: number
          order_id: number | null
          order_item_id: number | null
          product_id: number
          profile_id: number
          requested_quantity: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          backlog_status?: string
          created_at?: string
          fulfilled_quantity?: number
          id?: never
          order_id?: number | null
          order_item_id?: number | null
          product_id: number
          profile_id: number
          requested_quantity: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          backlog_status?: string
          created_at?: string
          fulfilled_quantity?: number
          id?: never
          order_id?: number | null
          order_item_id?: number | null
          product_id?: number
          profile_id?: number
          requested_quantity?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_order_backlog_items_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "shop_orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_order_backlog_items_order_item_id_fkey"
            columns: ["order_item_id"]
            isOneToOne: false
            referencedRelation: "shop_order_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_order_backlog_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_order_backlog_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_order_backlog_items_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_report_snapshots: {
        Row: {
          avg_days_to_pay: number | null
          avg_order_value: number
          collected_cash: number
          computed_by: string | null
          credit_applied: number
          credit_limit: number | null
          customer_group_id: number
          is_stale: boolean
          last_computed_at: string
          last_order_date: string | null
          on_time_pay_rate: number | null
          open_bill_count: number
          overdue_amount: number
          overdue_bill_count: number
          paid_bill_count: number
          payment_mix: NonNullable<Json>
          settlement_writeoff: number
          still_due: number
          store_credit_balance: number
          tenant_id: number
          total_billed: number
          total_orders: number
          unallocated_payments: number
          voided_bill_count: number
        }
        ComputedFields: never
        Insert: {
          avg_days_to_pay?: number | null
          avg_order_value?: number
          collected_cash?: number
          computed_by?: string | null
          credit_applied?: number
          credit_limit?: number | null
          customer_group_id: number
          is_stale?: boolean
          last_computed_at?: string
          last_order_date?: string | null
          on_time_pay_rate?: number | null
          open_bill_count?: number
          overdue_amount?: number
          overdue_bill_count?: number
          paid_bill_count?: number
          payment_mix?: NonNullable<Json>
          settlement_writeoff?: number
          still_due?: number
          store_credit_balance?: number
          tenant_id: number
          total_billed?: number
          total_orders?: number
          unallocated_payments?: number
          voided_bill_count?: number
        }
        Update: {
          avg_days_to_pay?: number | null
          avg_order_value?: number
          collected_cash?: number
          computed_by?: string | null
          credit_applied?: number
          credit_limit?: number | null
          customer_group_id?: number
          is_stale?: boolean
          last_computed_at?: string
          last_order_date?: string | null
          on_time_pay_rate?: number | null
          open_bill_count?: number
          overdue_amount?: number
          overdue_bill_count?: number
          paid_bill_count?: number
          payment_mix?: NonNullable<Json>
          settlement_writeoff?: number
          still_due?: number
          store_credit_balance?: number
          tenant_id?: number
          total_billed?: number
          total_orders?: number
          unallocated_payments?: number
          voided_bill_count?: number
        }
        Relationships: [
          {
            foreignKeyName: "customer_report_snapshots_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: true
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_report_snapshots_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      document_number_configs: {
        Row: {
          date_format: string | null
          doc_type: string
          id: number
          is_active: boolean
          padding: number
          period: string
          prefix: string
          separator: string
          sub_type_literal: string | null
          sub_type_mode: string
          tenant_id: number | null
          timezone: string
        }
        ComputedFields: never
        Insert: {
          date_format?: string | null
          doc_type: string
          id?: number
          is_active?: boolean
          padding?: number
          period: string
          prefix: string
          separator?: string
          sub_type_literal?: string | null
          sub_type_mode?: string
          tenant_id?: number | null
          timezone?: string
        }
        Update: {
          date_format?: string | null
          doc_type?: string
          id?: number
          is_active?: boolean
          padding?: number
          period?: string
          prefix?: string
          separator?: string
          sub_type_literal?: string | null
          sub_type_mode?: string
          tenant_id?: number | null
          timezone?: string
        }
        Relationships: [
          {
            foreignKeyName: "document_number_configs_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      document_number_counters: {
        Row: {
          doc_type: string
          last_value: number
          period_key: string
          sub_type: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          doc_type: string
          last_value?: number
          period_key: string
          sub_type?: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          doc_type?: string
          last_value?: number
          period_key?: string
          sub_type?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "document_number_counters_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      dropship_order_settlements: {
        Row: {
          calculated_cod_amount: number
          collected_cod_amount: number
          company_profit: number | null
          confirmed_at: string | null
          confirmed_by: string | null
          courier_cod_booked_at: string | null
          created_at: string
          currency_id: number | null
          discount_company_pay: number
          id: number
          merchant_payout_at: string | null
          profile_id: number | null
          remittance_at: string | null
          reseller_profit: number | null
          reseller_purchase_cost: number
          reseller_unit_purchase_cost: number
          return_reason_note: string | null
          shop_order_id: number
          status: Database["public"]["Enums"]["dropship_settlement_status"]
          tenant_id: number
          total_cost: number | null
          updated_at: string
          wallet_ledger_batch_id: string | null
        }
        ComputedFields: never
        Insert: {
          calculated_cod_amount?: number
          collected_cod_amount?: number
          company_profit?: number | null
          confirmed_at?: string | null
          confirmed_by?: string | null
          courier_cod_booked_at?: string | null
          created_at?: string
          currency_id?: number | null
          discount_company_pay?: number
          id?: never
          merchant_payout_at?: string | null
          profile_id?: number | null
          remittance_at?: string | null
          reseller_profit?: number | null
          reseller_purchase_cost?: number
          reseller_unit_purchase_cost?: number
          return_reason_note?: string | null
          shop_order_id: number
          status?: Database["public"]["Enums"]["dropship_settlement_status"]
          tenant_id: number
          total_cost?: number | null
          updated_at?: string
          wallet_ledger_batch_id?: string | null
        }
        Update: {
          calculated_cod_amount?: number
          collected_cod_amount?: number
          company_profit?: number | null
          confirmed_at?: string | null
          confirmed_by?: string | null
          courier_cod_booked_at?: string | null
          created_at?: string
          currency_id?: number | null
          discount_company_pay?: number
          id?: never
          merchant_payout_at?: string | null
          profile_id?: number | null
          remittance_at?: string | null
          reseller_profit?: number | null
          reseller_purchase_cost?: number
          reseller_unit_purchase_cost?: number
          return_reason_note?: string | null
          shop_order_id?: number
          status?: Database["public"]["Enums"]["dropship_settlement_status"]
          tenant_id?: number
          total_cost?: number | null
          updated_at?: string
          wallet_ledger_batch_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "dropship_order_settlements_currency_id_fkey"
            columns: ["currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dropship_order_settlements_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dropship_order_settlements_shop_order_id_fkey"
            columns: ["shop_order_id"]
            isOneToOne: true
            referencedRelation: "shop_orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dropship_order_settlements_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      dropship_settlement_charge_lines: {
        Row: {
          amount: number
          charge_type: Database["public"]["Enums"]["dropship_settlement_charge_type"]
          created_at: string
          id: number
          payer: Database["public"]["Enums"]["dropship_settlement_charge_payer"]
          settlement_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount?: number
          charge_type: Database["public"]["Enums"]["dropship_settlement_charge_type"]
          created_at?: string
          id?: never
          payer: Database["public"]["Enums"]["dropship_settlement_charge_payer"]
          settlement_id: number
          updated_at?: string
        }
        Update: {
          amount?: number
          charge_type?: Database["public"]["Enums"]["dropship_settlement_charge_type"]
          created_at?: string
          id?: never
          payer?: Database["public"]["Enums"]["dropship_settlement_charge_payer"]
          settlement_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "dropship_settlement_charge_lines_settlement_id_fkey"
            columns: ["settlement_id"]
            isOneToOne: false
            referencedRelation: "dropship_order_settlements"
            referencedColumns: ["id"]
          },
        ]
      }
      entity_tags: {
        Row: {
          created_at: string
          entity_id: string
          entity_type: string
          id: number
          tag_id: number
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          entity_id: string
          entity_type: string
          id?: number
          tag_id: number
          tenant_id: number
        }
        Update: {
          created_at?: string
          entity_id?: string
          entity_type?: string
          id?: number
          tag_id?: number
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "entity_tags_tag_id_fkey"
            columns: ["tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "entity_tags_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      global_currencies: {
        Row: {
          code: string
          country: string
          created_at: string
          id: number
          is_active: boolean
          is_system: boolean
          minor_units: number
          name: string
          symbol: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          country: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          minor_units?: number
          name: string
          symbol: string
          updated_at?: string
        }
        Update: {
          code?: string
          country?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          minor_units?: number
          name?: string
          symbol?: string
          updated_at?: string
        }
        Relationships: []
      }
      global_shipment_boxes: {
        Row: {
          box_number: string
          created_at: string
          id: number
          received_weight: number
          shipment_id: number
          shipping_weight: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          box_number: string
          created_at?: string
          id?: number
          received_weight: number
          shipment_id: number
          shipping_weight: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          box_number?: string
          created_at?: string
          id?: number
          received_weight?: number
          shipment_id?: number
          shipping_weight?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "global_shipment_boxes_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_boxes_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
        ]
      }
      global_shipment_item_outcomes: {
        Row: {
          batch_label: string | null
          cost: number | null
          created_at: string
          description: string | null
          id: number
          kind: Database["public"]["Enums"]["global_shipment_outcome_kind"]
          purchase_price: number
          quantity: number
          reason: Database["public"]["Enums"]["global_shipment_outcome_reason"]
          shipment_item_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          batch_label?: string | null
          cost?: number | null
          created_at?: string
          description?: string | null
          id?: number
          kind: Database["public"]["Enums"]["global_shipment_outcome_kind"]
          purchase_price?: number
          quantity: number
          reason: Database["public"]["Enums"]["global_shipment_outcome_reason"]
          shipment_item_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          batch_label?: string | null
          cost?: number | null
          created_at?: string
          description?: string | null
          id?: number
          kind?: Database["public"]["Enums"]["global_shipment_outcome_kind"]
          purchase_price?: number
          quantity?: number
          reason?: Database["public"]["Enums"]["global_shipment_outcome_reason"]
          shipment_item_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "global_shipment_item_outcomes_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_item_outcomes_shipment_item_id_fkey"
            columns: ["shipment_item_id"]
            isOneToOne: false
            referencedRelation: "global_shipment_items"
            referencedColumns: ["id"]
          },
        ]
      }
      global_shipment_items: {
        Row: {
          add_method: Database["public"]["Enums"]["global_shipment_item_add_method"]
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          landed_cost_bdt: number | null
          name: string
          ordered_quantity: number
          package_weight: number
          product_code: string | null
          product_id: number | null
          product_weight: number
          purchase_price: number
          received_quantity: number | null
          section_id: number | null
          shipment_id: number
          sort_order: number
          source_child_tenant_id: number | null
          source_id: number | null
          source_type: string | null
          updated_at: string
          vendor_id: number | null
        }
        ComputedFields: never
        Insert: {
          add_method?: Database["public"]["Enums"]["global_shipment_item_add_method"]
          barcode?: string | null
          created_at?: string
          id?: number
          image_url?: string | null
          landed_cost_bdt?: number | null
          name: string
          ordered_quantity: number
          package_weight?: number
          product_code?: string | null
          product_id?: number | null
          product_weight?: number
          purchase_price?: number
          received_quantity?: number | null
          section_id?: number | null
          shipment_id: number
          sort_order?: number
          source_child_tenant_id?: number | null
          source_id?: number | null
          source_type?: string | null
          updated_at?: string
          vendor_id?: number | null
        }
        Update: {
          add_method?: Database["public"]["Enums"]["global_shipment_item_add_method"]
          barcode?: string | null
          created_at?: string
          id?: number
          image_url?: string | null
          landed_cost_bdt?: number | null
          name?: string
          ordered_quantity?: number
          package_weight?: number
          product_code?: string | null
          product_id?: number | null
          product_weight?: number
          purchase_price?: number
          received_quantity?: number | null
          section_id?: number | null
          shipment_id?: number
          sort_order?: number
          source_child_tenant_id?: number | null
          source_id?: number | null
          source_type?: string | null
          updated_at?: string
          vendor_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "global_shipment_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_items_section_id_fkey"
            columns: ["section_id"]
            isOneToOne: false
            referencedRelation: "global_shipment_sections"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_items_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_items_source_child_tenant_id_fkey"
            columns: ["source_child_tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_items_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      global_shipment_outcome_vendor_credits: {
        Row: {
          created_at: string
          created_by_email: string | null
          credit_amount: number
          credit_note_id: number | null
          id: number
          new_purchase_price: number
          outcome_id: number
          previous_purchase_price: number
          quantity: number
          shipment_id: number
          shipment_item_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by_email?: string | null
          credit_amount: number
          credit_note_id?: number | null
          id?: number
          new_purchase_price: number
          outcome_id: number
          previous_purchase_price: number
          quantity: number
          shipment_id: number
          shipment_item_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by_email?: string | null
          credit_amount?: number
          credit_note_id?: number | null
          id?: number
          new_purchase_price?: number
          outcome_id?: number
          previous_purchase_price?: number
          quantity?: number
          shipment_id?: number
          shipment_item_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "global_shipment_outcome_vendor_credits_credit_note_id_fkey"
            columns: ["credit_note_id"]
            isOneToOne: false
            referencedRelation: "bills"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_outcome_vendor_credits_credit_note_id_fkey"
            columns: ["credit_note_id"]
            isOneToOne: false
            referencedRelation: "v_bills_unified"
            referencedColumns: ["bill_id"]
          },
          {
            foreignKeyName: "global_shipment_outcome_vendor_credits_credit_note_id_fkey"
            columns: ["credit_note_id"]
            isOneToOne: false
            referencedRelation: "v_kernel_bill_summaries"
            referencedColumns: ["bill_id"]
          },
          {
            foreignKeyName: "global_shipment_outcome_vendor_credits_outcome_id_fkey"
            columns: ["outcome_id"]
            isOneToOne: false
            referencedRelation: "global_shipment_item_outcomes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_outcome_vendor_credits_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_outcome_vendor_credits_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_outcome_vendor_credits_shipment_item_id_fkey"
            columns: ["shipment_item_id"]
            isOneToOne: false
            referencedRelation: "global_shipment_items"
            referencedColumns: ["id"]
          },
        ]
      }
      global_shipment_report_snapshots: {
        Row: {
          arrived_qty: number
          blended_fx_rate: number | null
          cargo_foreign_per_kg: number | null
          computed_by: string | null
          cost_by_currency: NonNullable<Json>
          damaged_qty: number
          foreign_currency: string | null
          freight_cost_bdt: number
          freight_foreign_amount: number | null
          freight_fx_rate: number | null
          goods_cost_bdt: number
          goods_foreign_amount: number | null
          gross_cost_bdt: number
          is_stale: boolean
          last_computed_at: string
          lost_qty: number
          missing_qty: number
          net_cash_profit_bdt: number
          net_cost_bdt: number
          other_qty: number
          product_fx_rate: number | null
          shipment_id: number
          should_arrive: number
          sold_cogs_bdt: number
          sold_qty: number
          tenant_id: number
          total_sell_bdt: number
          unpaid_total_bdt: number
          vendor_credit_bdt: number
          vendor_credit_count: number
          warehouse_remaining: number
          warehouse_stalled: number
          warehouse_value_bdt: number
        }
        ComputedFields: never
        Insert: {
          arrived_qty?: number
          blended_fx_rate?: number | null
          cargo_foreign_per_kg?: number | null
          computed_by?: string | null
          cost_by_currency?: NonNullable<Json>
          damaged_qty?: number
          foreign_currency?: string | null
          freight_cost_bdt?: number
          freight_foreign_amount?: number | null
          freight_fx_rate?: number | null
          goods_cost_bdt?: number
          goods_foreign_amount?: number | null
          gross_cost_bdt?: number
          is_stale?: boolean
          last_computed_at?: string
          lost_qty?: number
          missing_qty?: number
          net_cash_profit_bdt?: number
          net_cost_bdt?: number
          other_qty?: number
          product_fx_rate?: number | null
          shipment_id: number
          should_arrive?: number
          sold_cogs_bdt?: number
          sold_qty?: number
          tenant_id: number
          total_sell_bdt?: number
          unpaid_total_bdt?: number
          vendor_credit_bdt?: number
          vendor_credit_count?: number
          warehouse_remaining?: number
          warehouse_stalled?: number
          warehouse_value_bdt?: number
        }
        Update: {
          arrived_qty?: number
          blended_fx_rate?: number | null
          cargo_foreign_per_kg?: number | null
          computed_by?: string | null
          cost_by_currency?: NonNullable<Json>
          damaged_qty?: number
          foreign_currency?: string | null
          freight_cost_bdt?: number
          freight_foreign_amount?: number | null
          freight_fx_rate?: number | null
          goods_cost_bdt?: number
          goods_foreign_amount?: number | null
          gross_cost_bdt?: number
          is_stale?: boolean
          last_computed_at?: string
          lost_qty?: number
          missing_qty?: number
          net_cash_profit_bdt?: number
          net_cost_bdt?: number
          other_qty?: number
          product_fx_rate?: number | null
          shipment_id?: number
          should_arrive?: number
          sold_cogs_bdt?: number
          sold_qty?: number
          tenant_id?: number
          total_sell_bdt?: number
          unpaid_total_bdt?: number
          vendor_credit_bdt?: number
          vendor_credit_count?: number
          warehouse_remaining?: number
          warehouse_stalled?: number
          warehouse_value_bdt?: number
        }
        Relationships: [
          {
            foreignKeyName: "global_shipment_report_snapshots_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: true
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_report_snapshots_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      global_shipment_sections: {
        Row: {
          created_at: string
          id: number
          metadata: NonNullable<Json>
          shipment_id: number
          sort_order: number
          tenant_id: number
          title: string
          updated_at: string
          vendor_id: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          metadata?: NonNullable<Json>
          shipment_id: number
          sort_order?: number
          tenant_id: number
          title: string
          updated_at?: string
          vendor_id: number
        }
        Update: {
          created_at?: string
          id?: number
          metadata?: NonNullable<Json>
          shipment_id?: number
          sort_order?: number
          tenant_id?: number
          title?: string
          updated_at?: string
          vendor_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "global_shipment_sections_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_sections_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipment_sections_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      global_shipments: {
        Row: {
          archived_at: string | null
          assigned_child_tenant_id: number | null
          buckets: NonNullable<Json>
          cargo_company_id: number | null
          cargo_invoice_total: number | null
          closed_at: string | null
          costs_locked: boolean
          costs_locked_at: string | null
          costs_locked_by: string | null
          created_at: string
          flight_boarded_date: string | null
          id: number
          inventory_added: boolean
          is_archived: boolean
          is_closed: boolean
          name: string
          progress_flow_id: number | null
          progress_tag_id: number | null
          public_tracking_token: string | null
          purchase_invoice_total: number | null
          received_date: string | null
          received_weight: number | null
          shipment_cost_currency_id: number | null
          shipment_purchase_currency_id: number | null
          status: string
          stock_ready: boolean
          tenant_id: number
          tenant_shipment_id: number | null
          total_weight_kg: number | null
          type: Database["public"]["Enums"]["global_shipment_type"]
          updated_at: string
          vendor_id: number | null
          global_shipment_costs_are_locked: boolean | null
          global_shipment_stock_is_posted: boolean | null
        }
        ComputedFields:
          | "global_shipment_costs_are_locked"
          | "global_shipment_stock_is_posted"
        Insert: {
          archived_at?: string | null
          assigned_child_tenant_id?: number | null
          buckets?: NonNullable<Json>
          cargo_company_id?: number | null
          cargo_invoice_total?: number | null
          closed_at?: string | null
          costs_locked?: boolean
          costs_locked_at?: string | null
          costs_locked_by?: string | null
          created_at?: string
          flight_boarded_date?: string | null
          id?: number
          inventory_added?: boolean
          is_archived?: boolean
          is_closed?: boolean
          name: string
          progress_flow_id?: number | null
          progress_tag_id?: number | null
          public_tracking_token?: string | null
          purchase_invoice_total?: number | null
          received_date?: string | null
          received_weight?: number | null
          shipment_cost_currency_id?: number | null
          shipment_purchase_currency_id?: number | null
          status?: string
          stock_ready?: boolean
          tenant_id: number
          tenant_shipment_id?: number | null
          total_weight_kg?: number | null
          type?: Database["public"]["Enums"]["global_shipment_type"]
          updated_at?: string
          vendor_id?: number | null
        }
        Update: {
          archived_at?: string | null
          assigned_child_tenant_id?: number | null
          buckets?: NonNullable<Json>
          cargo_company_id?: number | null
          cargo_invoice_total?: number | null
          closed_at?: string | null
          costs_locked?: boolean
          costs_locked_at?: string | null
          costs_locked_by?: string | null
          created_at?: string
          flight_boarded_date?: string | null
          id?: number
          inventory_added?: boolean
          is_archived?: boolean
          is_closed?: boolean
          name?: string
          progress_flow_id?: number | null
          progress_tag_id?: number | null
          public_tracking_token?: string | null
          purchase_invoice_total?: number | null
          received_date?: string | null
          received_weight?: number | null
          shipment_cost_currency_id?: number | null
          shipment_purchase_currency_id?: number | null
          status?: string
          stock_ready?: boolean
          tenant_id?: number
          tenant_shipment_id?: number | null
          total_weight_kg?: number | null
          type?: Database["public"]["Enums"]["global_shipment_type"]
          updated_at?: string
          vendor_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "global_shipments_assigned_child_tenant_id_fkey"
            columns: ["assigned_child_tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipments_cargo_company_id_fkey"
            columns: ["cargo_company_id"]
            isOneToOne: false
            referencedRelation: "cargo_companies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipments_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipments_progress_flow_id_fkey"
            columns: ["progress_flow_id"]
            isOneToOne: false
            referencedRelation: "shipment_progress_flows"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipments_progress_tag_id_fkey"
            columns: ["progress_tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipments_shipment_cost_currency_id_fkey"
            columns: ["shipment_cost_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipments_shipment_purchase_currency_id_fkey"
            columns: ["shipment_purchase_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_shipments_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      global_stock_types: {
        Row: {
          created_at: string
          description: string
          id: number
          is_sellable: boolean
          sort_order: number
          tenant_id: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description: string
          id?: number
          is_sellable?: boolean
          sort_order?: number
          tenant_id?: number | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string
          id?: number
          is_sellable?: boolean
          sort_order?: number
          tenant_id?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "global_stock_types_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      global_stocks: {
        Row: {
          archived_at: string | null
          availability: Database["public"]["Enums"]["stock_availability"]
          created_at: string
          grade_tag_id: number | null
          id: number
          is_archived: boolean
          is_usable: boolean
          location_id: number | null
          outcome_id: number | null
          product_id: number | null
          quantity: number
          shipment_item_id: number
          stock_type_id: number | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          archived_at?: string | null
          availability?: Database["public"]["Enums"]["stock_availability"]
          created_at?: string
          grade_tag_id?: number | null
          id?: number
          is_archived?: boolean
          is_usable?: boolean
          location_id?: number | null
          outcome_id?: number | null
          product_id?: number | null
          quantity?: number
          shipment_item_id: number
          stock_type_id?: number | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          archived_at?: string | null
          availability?: Database["public"]["Enums"]["stock_availability"]
          created_at?: string
          grade_tag_id?: number | null
          id?: number
          is_archived?: boolean
          is_usable?: boolean
          location_id?: number | null
          outcome_id?: number | null
          product_id?: number | null
          quantity?: number
          shipment_item_id?: number
          stock_type_id?: number | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "global_stocks_grade_tag_id_fkey"
            columns: ["grade_tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_stocks_location_id_fkey"
            columns: ["location_id"]
            isOneToOne: false
            referencedRelation: "stock_locations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_stocks_outcome_id_fkey"
            columns: ["outcome_id"]
            isOneToOne: false
            referencedRelation: "global_shipment_item_outcomes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_stocks_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_stocks_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_stocks_shipment_item_id_fkey"
            columns: ["shipment_item_id"]
            isOneToOne: false
            referencedRelation: "global_shipment_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_stocks_stock_type_id_fkey"
            columns: ["stock_type_id"]
            isOneToOne: false
            referencedRelation: "global_stock_types"
            referencedColumns: ["id"]
          },
        ]
      }
      investors: {
        Row: {
          address: string | null
          created_at: string
          currency_code: string
          email: string | null
          id: number
          is_active: boolean
          name: string
          notes: string | null
          phone: string | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          address?: string | null
          created_at?: string
          currency_code?: string
          email?: string | null
          id?: number
          is_active?: boolean
          name: string
          notes?: string | null
          phone?: string | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          address?: string | null
          created_at?: string
          currency_code?: string
          email?: string | null
          id?: number
          is_active?: boolean
          name?: string
          notes?: string | null
          phone?: string | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "investors_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      invoice_brands: {
        Row: {
          address: string
          branch: string | null
          created_at: string
          email: string | null
          id: number
          name: string
          phone: string | null
          store: string | null
          tenant_id: number
          updated_at: string
          whatsapp: string | null
        }
        ComputedFields: never
        Insert: {
          address: string
          branch?: string | null
          created_at?: string
          email?: string | null
          id?: number
          name: string
          phone?: string | null
          store?: string | null
          tenant_id: number
          updated_at?: string
          whatsapp?: string | null
        }
        Update: {
          address?: string
          branch?: string | null
          created_at?: string
          email?: string | null
          id?: number
          name?: string
          phone?: string | null
          store?: string | null
          tenant_id?: number
          updated_at?: string
          whatsapp?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "invoice_brands_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      invoice_write_offs: {
        Row: {
          amount: number
          approved_by: string | null
          created_at: string
          id: number
          invoice_id: number
          note: string | null
          payment_id: number | null
          reason: string
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          amount: number
          approved_by?: string | null
          created_at?: string
          id?: never
          invoice_id: number
          note?: string | null
          payment_id?: number | null
          reason: string
          tenant_id: number
        }
        Update: {
          amount?: number
          approved_by?: string | null
          created_at?: string
          id?: never
          invoice_id?: number
          note?: string | null
          payment_id?: number | null
          reason?: string
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "invoice_write_offs_payment_id_fkey"
            columns: ["payment_id"]
            isOneToOne: false
            referencedRelation: "pays"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "invoice_write_offs_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      koba_brands: {
        Row: {
          created_at: string
          id: number
          name: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          name: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          name?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "koba_brands_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      koba_cart_items: {
        Row: {
          barcode: string | null
          brand: string | null
          cart_id: number
          case_size: number
          commission: number | null
          commission_percentage: number | null
          created_at: string
          custom_price_gbp: number | null
          id: number
          image_url: string | null
          koba_product_id: string | null
          name: string
          product_code: string | null
          product_id: string
          quantity: number
          unit_price_gbp: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          barcode?: string | null
          brand?: string | null
          cart_id: number
          case_size?: number
          commission?: number | null
          commission_percentage?: number | null
          created_at?: string
          custom_price_gbp?: number | null
          id?: number
          image_url?: string | null
          koba_product_id?: string | null
          name: string
          product_code?: string | null
          product_id: string
          quantity?: number
          unit_price_gbp?: number | null
          updated_at?: string
        }
        Update: {
          barcode?: string | null
          brand?: string | null
          cart_id?: number
          case_size?: number
          commission?: number | null
          commission_percentage?: number | null
          created_at?: string
          custom_price_gbp?: number | null
          id?: number
          image_url?: string | null
          koba_product_id?: string | null
          name?: string
          product_code?: string | null
          product_id?: string
          quantity?: number
          unit_price_gbp?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "koba_cart_items_cart_id_fkey"
            columns: ["cart_id"]
            isOneToOne: false
            referencedRelation: "koba_carts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "koba_cart_items_koba_product_id_fkey"
            columns: ["koba_product_id"]
            isOneToOne: false
            referencedRelation: "koba_products"
            referencedColumns: ["id"]
          },
        ]
      }
      koba_carts: {
        Row: {
          created_at: string
          customer_group_id: number | null
          id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_group_id?: number | null
          id?: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          customer_group_id?: number | null
          id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "koba_carts_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "koba_carts_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      koba_categories: {
        Row: {
          created_at: string
          id: number
          name: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          name: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          name?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "koba_categories_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      koba_order_items: {
        Row: {
          barcode: string | null
          brand: string | null
          case_size: number
          commission: number | null
          commission_percentage: number | null
          confirmed_quantity: number | null
          created_at: string
          delivered_quantity: number
          id: number
          image_url: string | null
          name: string
          order_id: number
          product_code: string | null
          product_id: string
          quantity: number
          unit_price_gbp: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          barcode?: string | null
          brand?: string | null
          case_size?: number
          commission?: number | null
          commission_percentage?: number | null
          confirmed_quantity?: number | null
          created_at?: string
          delivered_quantity?: number
          id?: number
          image_url?: string | null
          name: string
          order_id: number
          product_code?: string | null
          product_id: string
          quantity?: number
          unit_price_gbp?: number | null
          updated_at?: string
        }
        Update: {
          barcode?: string | null
          brand?: string | null
          case_size?: number
          commission?: number | null
          commission_percentage?: number | null
          confirmed_quantity?: number | null
          created_at?: string
          delivered_quantity?: number
          id?: number
          image_url?: string | null
          name?: string
          order_id?: number
          product_code?: string | null
          product_id?: string
          quantity?: number
          unit_price_gbp?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "koba_order_items_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "koba_orders"
            referencedColumns: ["id"]
          },
        ]
      }
      koba_orders: {
        Row: {
          cod_charge: number | null
          created_at: string
          customer_group_id: number | null
          delivery_adjustment: number | null
          extra_profit_company: number | null
          extra_profit_user: number | null
          free_delivery: boolean
          id: number
          invoice_charge: number | null
          item_count: number
          net_order_commission: number | null
          note: string | null
          packing_charge: number | null
          shipping_address: string | null
          shipping_district: string | null
          shipping_name: string | null
          shipping_phone: string | null
          shipping_thana: string | null
          status: Database["public"]["Enums"]["koba_order_status"]
          subtotal_gbp: number | null
          tenant_id: number
          total_commission: number | null
          updated_at: string
          user_name: string | null
        }
        ComputedFields: never
        Insert: {
          cod_charge?: number | null
          created_at?: string
          customer_group_id?: number | null
          delivery_adjustment?: number | null
          extra_profit_company?: number | null
          extra_profit_user?: number | null
          free_delivery?: boolean
          id?: number
          invoice_charge?: number | null
          item_count?: number
          net_order_commission?: number | null
          note?: string | null
          packing_charge?: number | null
          shipping_address?: string | null
          shipping_district?: string | null
          shipping_name?: string | null
          shipping_phone?: string | null
          shipping_thana?: string | null
          status?: Database["public"]["Enums"]["koba_order_status"]
          subtotal_gbp?: number | null
          tenant_id: number
          total_commission?: number | null
          updated_at?: string
          user_name?: string | null
        }
        Update: {
          cod_charge?: number | null
          created_at?: string
          customer_group_id?: number | null
          delivery_adjustment?: number | null
          extra_profit_company?: number | null
          extra_profit_user?: number | null
          free_delivery?: boolean
          id?: number
          invoice_charge?: number | null
          item_count?: number
          net_order_commission?: number | null
          note?: string | null
          packing_charge?: number | null
          shipping_address?: string | null
          shipping_district?: string | null
          shipping_name?: string | null
          shipping_phone?: string | null
          shipping_thana?: string | null
          status?: Database["public"]["Enums"]["koba_order_status"]
          subtotal_gbp?: number | null
          tenant_id?: number
          total_commission?: number | null
          updated_at?: string
          user_name?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "koba_orders_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "koba_orders_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      koba_products: {
        Row: {
          barcode: string | null
          brand_id: number | null
          category_id: number | null
          commission: number | null
          commission_percentage: number | null
          created_at: string
          currency: string | null
          description: string | null
          id: string
          image_url: string | null
          in_stock: boolean
          name: string
          permalink: string | null
          price: number
          raw_data: NonNullable<Json>
          regular_price: number | null
          sale_price: number | null
          sku: string | null
          slug: string | null
          source_id: string
          source_type: string
          stock_quantity: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          barcode?: string | null
          brand_id?: number | null
          category_id?: number | null
          commission?: number | null
          commission_percentage?: number | null
          created_at?: string
          currency?: string | null
          description?: string | null
          id?: string
          image_url?: string | null
          in_stock?: boolean
          name: string
          permalink?: string | null
          price?: number
          raw_data: NonNullable<Json>
          regular_price?: number | null
          sale_price?: number | null
          sku?: string | null
          slug?: string | null
          source_id: string
          source_type: string
          stock_quantity?: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          barcode?: string | null
          brand_id?: number | null
          category_id?: number | null
          commission?: number | null
          commission_percentage?: number | null
          created_at?: string
          currency?: string | null
          description?: string | null
          id?: string
          image_url?: string | null
          in_stock?: boolean
          name?: string
          permalink?: string | null
          price?: number
          raw_data?: NonNullable<Json>
          regular_price?: number | null
          sale_price?: number | null
          sku?: string | null
          slug?: string | null
          source_id?: string
          source_type?: string
          stock_quantity?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "koba_products_brand_id_fkey"
            columns: ["brand_id"]
            isOneToOne: false
            referencedRelation: "koba_brands"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "koba_products_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "koba_categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "koba_products_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      koba_retail_settings: {
        Row: {
          cod_charge_pct: number | null
          created_at: string | null
          delivery_rates: Json | null
          extra_profit_company_pct: number | null
          extra_profit_user_pct: number | null
          gateway_charge_flat: number | null
          id: number
          invoice_charge_flat: number | null
          packing_charge_flat: number | null
          tenant_id: number
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          cod_charge_pct?: number | null
          created_at?: string | null
          delivery_rates?: Json | null
          extra_profit_company_pct?: number | null
          extra_profit_user_pct?: number | null
          gateway_charge_flat?: number | null
          id?: number
          invoice_charge_flat?: number | null
          packing_charge_flat?: number | null
          tenant_id: number
          updated_at?: string | null
        }
        Update: {
          cod_charge_pct?: number | null
          created_at?: string | null
          delivery_rates?: Json | null
          extra_profit_company_pct?: number | null
          extra_profit_user_pct?: number | null
          gateway_charge_flat?: number | null
          id?: number
          invoice_charge_flat?: number | null
          packing_charge_flat?: number | null
          tenant_id?: number
          updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "koba_retail_settings_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: true
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      markets: {
        Row: {
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_system: boolean
          name: string
          region: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          name: string
          region: string
          updated_at?: string
        }
        Update: {
          code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          name?: string
          region?: string
          updated_at?: string
        }
        Relationships: []
      }
      membership_grants: {
        Row: {
          action: string
          created_at: string
          created_by_email: string | null
          effect: string
          id: number
          membership_id: number
          module_key: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          action: string
          created_at?: string
          created_by_email?: string | null
          effect: string
          id?: number
          membership_id: number
          module_key: string
          updated_at?: string
        }
        Update: {
          action?: string
          created_at?: string
          created_by_email?: string | null
          effect?: string
          id?: number
          membership_id?: number
          module_key?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "membership_grants_membership_id_fkey"
            columns: ["membership_id"]
            isOneToOne: false
            referencedRelation: "memberships"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "membership_grants_module_key_fkey"
            columns: ["module_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
        ]
      }
      memberships: {
        Row: {
          accent_color: string | null
          created_at: string
          email: string
          id: number
          investor_id: number | null
          is_active: boolean
          name: string | null
          preference: NonNullable<Json>
          role: Database["public"]["Enums"]["app_role"]
          tenant_id: number | null
          tenant_role_id: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          accent_color?: string | null
          created_at?: string
          email: string
          id?: number
          investor_id?: number | null
          is_active?: boolean
          name?: string | null
          preference?: NonNullable<Json>
          role: Database["public"]["Enums"]["app_role"]
          tenant_id?: number | null
          tenant_role_id?: number | null
          updated_at?: string
        }
        Update: {
          accent_color?: string | null
          created_at?: string
          email?: string
          id?: number
          investor_id?: number | null
          is_active?: boolean
          name?: string | null
          preference?: NonNullable<Json>
          role?: Database["public"]["Enums"]["app_role"]
          tenant_id?: number | null
          tenant_role_id?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "memberships_investor_id_fkey"
            columns: ["investor_id"]
            isOneToOne: false
            referencedRelation: "investors"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "memberships_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "memberships_tenant_role_id_fkey"
            columns: ["tenant_role_id"]
            isOneToOne: false
            referencedRelation: "tenant_roles"
            referencedColumns: ["id"]
          },
        ]
      }
      module_actions: {
        Row: {
          action: string
          created_at: string
          description: string | null
          id: number
          is_active: boolean
          module_key: string
          scope: string
          tenant_configurable: boolean
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          action: string
          created_at?: string
          description?: string | null
          id?: number
          is_active?: boolean
          module_key: string
          scope: string
          tenant_configurable?: boolean
          updated_at?: string
        }
        Update: {
          action?: string
          created_at?: string
          description?: string | null
          id?: number
          is_active?: boolean
          module_key?: string
          scope?: string
          tenant_configurable?: boolean
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "module_actions_module_key_fkey"
            columns: ["module_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
        ]
      }
      modules: {
        Row: {
          created_at: string
          description: string | null
          id: number
          is_active: boolean
          key: string
          name: string
          parent_module_key: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          id?: number
          is_active?: boolean
          key: string
          name: string
          parent_module_key?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          id?: number
          is_active?: boolean
          key?: string
          name?: string
          parent_module_key?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "modules_parent_module_key_fkey"
            columns: ["parent_module_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
        ]
      }
      money_purposes: {
        Row: {
          allowed_profile_types:
            | Database["public"]["Enums"]["profile_party_type"][]
            | null
          code: string
          custody_effect: string
          direction: string
          group_code: string
          is_active: boolean
          label: string
          legacy_source: string | null
          module_key: string
          party_rule: string
        }
        ComputedFields: never
        Insert: {
          allowed_profile_types?:
            | Database["public"]["Enums"]["profile_party_type"][]
            | null
          code: string
          custody_effect: string
          direction: string
          group_code: string
          is_active?: boolean
          label: string
          legacy_source?: string | null
          module_key?: string
          party_rule: string
        }
        Update: {
          allowed_profile_types?:
            | Database["public"]["Enums"]["profile_party_type"][]
            | null
          code?: string
          custody_effect?: string
          direction?: string
          group_code?: string
          is_active?: boolean
          label?: string
          legacy_source?: string | null
          module_key?: string
          party_rule?: string
        }
        Relationships: []
      }
      notification_delivery_log: {
        Row: {
          channel: string
          created_at: string
          error_message: string | null
          id: string
          notification_id: string
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          channel: string
          created_at?: string
          error_message?: string | null
          id?: string
          notification_id: string
          status: string
          user_id: string
        }
        Update: {
          channel?: string
          created_at?: string
          error_message?: string | null
          id?: string
          notification_id?: string
          status?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notification_delivery_log_notification_id_fkey"
            columns: ["notification_id"]
            isOneToOne: false
            referencedRelation: "notifications"
            referencedColumns: ["id"]
          },
        ]
      }
      notification_dispatch_settings: {
        Row: {
          functions_url: string
          id: number
          service_role_key: string | null
        }
        ComputedFields: never
        Insert: {
          functions_url?: string
          id?: number
          service_role_key?: string | null
        }
        Update: {
          functions_url?: string
          id?: number
          service_role_key?: string | null
        }
        Relationships: []
      }
      notification_recipients: {
        Row: {
          created_at: string
          id: string
          notification_id: string
          read_at: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          notification_id: string
          read_at?: string | null
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          notification_id?: string
          read_at?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notification_recipients_notification_id_fkey"
            columns: ["notification_id"]
            isOneToOne: false
            referencedRelation: "notifications"
            referencedColumns: ["id"]
          },
        ]
      }
      notifications: {
        Row: {
          body: string | null
          created_at: string
          entity_id: string | null
          entity_type: string | null
          event_type: string
          id: string
          link_path: string | null
          operating_tenant_id: number | null
          tenant_id: number
          title: string
        }
        ComputedFields: never
        Insert: {
          body?: string | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string | null
          event_type: string
          id?: string
          link_path?: string | null
          operating_tenant_id?: number | null
          tenant_id: number
          title: string
        }
        Update: {
          body?: string | null
          created_at?: string
          entity_id?: string | null
          entity_type?: string | null
          event_type?: string
          id?: string
          link_path?: string | null
          operating_tenant_id?: number | null
          tenant_id?: number
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "notifications_operating_tenant_id_fkey"
            columns: ["operating_tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pay_allocations: {
        Row: {
          amount: number
          bill_id: number | null
          commerce_invoice_id: number | null
          created_at: string
          global_invoice_id: number | null
          id: number
          invoice_id: number | null
          payment_id: number
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          amount: number
          bill_id?: number | null
          commerce_invoice_id?: number | null
          created_at?: string
          global_invoice_id?: number | null
          id?: number
          invoice_id?: number | null
          payment_id: number
          tenant_id: number
        }
        Update: {
          amount?: number
          bill_id?: number | null
          commerce_invoice_id?: number | null
          created_at?: string
          global_invoice_id?: number | null
          id?: number
          invoice_id?: number | null
          payment_id?: number
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "payment_allocations_payment_id_fkey"
            columns: ["payment_id"]
            isOneToOne: false
            referencedRelation: "pays"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "payment_allocations_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pay_instruments: {
        Row: {
          amount: number
          bd_bank_id: number | null
          bounced_at: string | null
          cashbook_point_id: number | null
          cheque_date: string | null
          cheque_number: string | null
          created_at: string
          id: number
          payment_id: number
          payment_method_code: string
          reference: string | null
          sort_order: number
        }
        ComputedFields: never
        Insert: {
          amount: number
          bd_bank_id?: number | null
          bounced_at?: string | null
          cashbook_point_id?: number | null
          cheque_date?: string | null
          cheque_number?: string | null
          created_at?: string
          id?: number
          payment_id: number
          payment_method_code: string
          reference?: string | null
          sort_order?: number
        }
        Update: {
          amount?: number
          bd_bank_id?: number | null
          bounced_at?: string | null
          cashbook_point_id?: number | null
          cheque_date?: string | null
          cheque_number?: string | null
          created_at?: string
          id?: number
          payment_id?: number
          payment_method_code?: string
          reference?: string | null
          sort_order?: number
        }
        Relationships: [
          {
            foreignKeyName: "global_payment_instruments_bd_bank_id_fkey"
            columns: ["bd_bank_id"]
            isOneToOne: false
            referencedRelation: "bd_banks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_payment_instruments_payment_id_fkey"
            columns: ["payment_id"]
            isOneToOne: false
            referencedRelation: "pays"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_payment_instruments_payment_method_code_fkey"
            columns: ["payment_method_code"]
            isOneToOne: false
            referencedRelation: "payment_methods"
            referencedColumns: ["code"]
          },
        ]
      }
      payment_methods: {
        Row: {
          category: string
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_system: boolean
          name: string
          scope: string
          sort_order: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          category: string
          code: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          name: string
          scope: string
          sort_order?: number
          updated_at?: string
        }
        Update: {
          category?: string
          code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          name?: string
          scope?: string
          sort_order?: number
          updated_at?: string
        }
        Relationships: []
      }
      pays: {
        Row: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          cashbook_point_id?: number | null
          cashbook_point_pot_id?: number | null
          collection_source?: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name?: string | null
          created_at?: string
          customer_group_id?: number | null
          description?: string | null
          exchange_rate?: number
          foreign_amount?: number | null
          from_profile_id?: number | null
          id?: number
          idempotency_key?: string | null
          method?: string | null
          note?: string | null
          payment_date?: string
          profile_id?: number | null
          purpose_code?: string | null
          quote_currency_code?: string
          reference?: string | null
          settlement_currency_code?: string
          shop_order_id?: number | null
          source?: string
          source_amount?: number | null
          source_currency_code?: string | null
          source_id?: string | null
          source_type?: string | null
          tenant_id: number
          to_profile_id?: number | null
          transaction_rate?: number | null
          unallocated_amount?: number
          voided_at?: string | null
        }
        Update: {
          amount?: number
          cashbook_point_id?: number | null
          cashbook_point_pot_id?: number | null
          collection_source?: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name?: string | null
          created_at?: string
          customer_group_id?: number | null
          description?: string | null
          exchange_rate?: number
          foreign_amount?: number | null
          from_profile_id?: number | null
          id?: number
          idempotency_key?: string | null
          method?: string | null
          note?: string | null
          payment_date?: string
          profile_id?: number | null
          purpose_code?: string | null
          quote_currency_code?: string
          reference?: string | null
          settlement_currency_code?: string
          shop_order_id?: number | null
          source?: string
          source_amount?: number | null
          source_currency_code?: string | null
          source_id?: string | null
          source_type?: string | null
          tenant_id?: number
          to_profile_id?: number | null
          transaction_rate?: number | null
          unallocated_amount?: number
          voided_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "global_payments_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_payments_shop_order_id_fkey"
            columns: ["shop_order_id"]
            isOneToOne: false
            referencedRelation: "shop_orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "payments_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pays_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pays_purpose_code_fkey"
            columns: ["purpose_code"]
            isOneToOne: false
            referencedRelation: "money_purposes"
            referencedColumns: ["code"]
          },
        ]
      }
      pickup_locations: {
        Row: {
          created_at: string
          district: string
          id: string
          is_active: boolean
          location_name: string
          notes: string | null
          phone_primary: string
          phone_secondary: string | null
          pickup_address: string
          store_name: string | null
          tenant_id: number
          thana: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          district?: string
          id?: string
          is_active?: boolean
          location_name: string
          notes?: string | null
          phone_primary: string
          phone_secondary?: string | null
          pickup_address: string
          store_name?: string | null
          tenant_id: number
          thana: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          district?: string
          id?: string
          is_active?: boolean
          location_name?: string
          notes?: string | null
          phone_primary?: string
          phone_secondary?: string | null
          pickup_address?: string
          store_name?: string | null
          tenant_id?: number
          thana?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pickup_locations_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_batch_parcel_alloc: {
        Row: {
          allocated_qty: number
          created_at: string
          id: number
          parcel_id: number
          purchase_batch_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          allocated_qty?: number
          created_at?: string
          id?: number
          parcel_id: number
          purchase_batch_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          allocated_qty?: number
          created_at?: string
          id?: number
          parcel_id?: number
          purchase_batch_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_batch_parcel_alloc_parcel_id_fkey"
            columns: ["parcel_id"]
            isOneToOne: false
            referencedRelation: "pp_origin_parcels"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_batch_parcel_alloc_purchase_batch_id_fkey"
            columns: ["purchase_batch_id"]
            isOneToOne: true
            referencedRelation: "pp_purchase_batches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_batch_parcel_alloc_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_bundle_box_lines: {
        Row: {
          box_id: number
          created_at: string
          deleted_at: string | null
          delivered_qty: number
          id: number
          order_line_id: number
          packed_qty: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          box_id: number
          created_at?: string
          deleted_at?: string | null
          delivered_qty?: number
          id?: never
          order_line_id: number
          packed_qty: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          box_id?: number
          created_at?: string
          deleted_at?: string | null
          delivered_qty?: number
          id?: never
          order_line_id?: number
          packed_qty?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_bundle_box_lines_box_id_fkey"
            columns: ["box_id"]
            isOneToOne: false
            referencedRelation: "pp_bundle_boxes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_bundle_box_lines_order_line_id_fkey"
            columns: ["order_line_id"]
            isOneToOne: false
            referencedRelation: "pp_order_lines"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_bundle_box_lines_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_bundle_boxes: {
        Row: {
          box_no: number
          bundle_id: number
          created_at: string
          deleted_at: string | null
          id: number
          tenant_id: number
          updated_at: string
          weight_kg: number | null
        }
        ComputedFields: never
        Insert: {
          box_no: number
          bundle_id: number
          created_at?: string
          deleted_at?: string | null
          id?: never
          tenant_id: number
          updated_at?: string
          weight_kg?: number | null
        }
        Update: {
          box_no?: number
          bundle_id?: number
          created_at?: string
          deleted_at?: string | null
          id?: never
          tenant_id?: number
          updated_at?: string
          weight_kg?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "pp_bundle_boxes_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_cargo_claims: {
        Row: {
          applied_amount: number
          cargo_bill_id: number | null
          claim_amount: number
          claim_type: string
          created_at: string
          created_by: string | null
          currency_code: string
          deleted_at: string | null
          excess_debit_amount: number
          id: number
          liability_party: string
          notes: string | null
          pp_cargo_group_id: number
          pp_shipment_id: number
          pp_shipment_line_id: number
          qty: number
          status: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          applied_amount?: number
          cargo_bill_id?: number | null
          claim_amount: number
          claim_type: string
          created_at?: string
          created_by?: string | null
          currency_code?: string
          deleted_at?: string | null
          excess_debit_amount?: number
          id?: number
          liability_party?: string
          notes?: string | null
          pp_cargo_group_id: number
          pp_shipment_id: number
          pp_shipment_line_id: number
          qty: number
          status?: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          applied_amount?: number
          cargo_bill_id?: number | null
          claim_amount?: number
          claim_type?: string
          created_at?: string
          created_by?: string | null
          currency_code?: string
          deleted_at?: string | null
          excess_debit_amount?: number
          id?: number
          liability_party?: string
          notes?: string | null
          pp_cargo_group_id?: number
          pp_shipment_id?: number
          pp_shipment_line_id?: number
          qty?: number
          status?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_cargo_claims_pp_cargo_group_id_fkey"
            columns: ["pp_cargo_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_cargo_claims_pp_shipment_id_fkey"
            columns: ["pp_shipment_id"]
            isOneToOne: false
            referencedRelation: "pp_shipment"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_cargo_claims_pp_shipment_line_id_fkey"
            columns: ["pp_shipment_line_id"]
            isOneToOne: false
            referencedRelation: "pp_shipment_line"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_cargo_claims_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_order_lines: {
        Row: {
          added_to_cart_at: string | null
          ar_bill_id: number | null
          bill_id: number | null
          cancelled_qty: number
          cart_qty: number
          created_at: string
          currency_code: string | null
          deleted_at: string | null
          delivered_qty: number
          description: string | null
          id: number
          image_url: string | null
          in_flight_qty: number
          is_added_to_cart: boolean
          local_damaged_qty: number
          local_lost_qty: number
          local_warehouse_qty: number
          needed_qty: number
          origin_order_number: string | null
          payment_ref: string | null
          placed_qty: number | null
          placement_status: string
          pp_customer_group_id: number
          pp_supplier_group_id: number | null
          product_name: string | null
          purchase_request_id: number
          shipment_id: number | null
          status: string
          tenant_id: number
          tracking_id: string | null
          tracking_ids: string[]
          tracking_url: string | null
          tracking_urls: string[]
          unit_price: number | null
          updated_at: string
          url: string
          web_purchase_price: number | null
        }
        ComputedFields: never
        Insert: {
          added_to_cart_at?: string | null
          ar_bill_id?: number | null
          bill_id?: number | null
          cancelled_qty?: number
          cart_qty?: number
          created_at?: string
          currency_code?: string | null
          deleted_at?: string | null
          delivered_qty?: number
          description?: string | null
          id?: number
          image_url?: string | null
          in_flight_qty?: number
          is_added_to_cart?: boolean
          local_damaged_qty?: number
          local_lost_qty?: number
          local_warehouse_qty?: number
          needed_qty: number
          origin_order_number?: string | null
          payment_ref?: string | null
          placed_qty?: number | null
          placement_status?: string
          pp_customer_group_id: number
          pp_supplier_group_id?: number | null
          product_name?: string | null
          purchase_request_id: number
          shipment_id?: number | null
          status?: string
          tenant_id: number
          tracking_id?: string | null
          tracking_ids?: string[]
          tracking_url?: string | null
          tracking_urls?: string[]
          unit_price?: number | null
          updated_at?: string
          url: string
          web_purchase_price?: number | null
        }
        Update: {
          added_to_cart_at?: string | null
          ar_bill_id?: number | null
          bill_id?: number | null
          cancelled_qty?: number
          cart_qty?: number
          created_at?: string
          currency_code?: string | null
          deleted_at?: string | null
          delivered_qty?: number
          description?: string | null
          id?: number
          image_url?: string | null
          in_flight_qty?: number
          is_added_to_cart?: boolean
          local_damaged_qty?: number
          local_lost_qty?: number
          local_warehouse_qty?: number
          needed_qty?: number
          origin_order_number?: string | null
          payment_ref?: string | null
          placed_qty?: number | null
          placement_status?: string
          pp_customer_group_id?: number
          pp_supplier_group_id?: number | null
          product_name?: string | null
          purchase_request_id?: number
          shipment_id?: number | null
          status?: string
          tenant_id?: number
          tracking_id?: string | null
          tracking_ids?: string[]
          tracking_url?: string | null
          tracking_urls?: string[]
          unit_price?: number | null
          updated_at?: string
          url?: string
          web_purchase_price?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "pp_order_lines_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "pp_order_lines_pp_customer_group_id_fkey"
            columns: ["pp_customer_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_order_lines_pp_supplier_group_id_fkey"
            columns: ["pp_supplier_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_order_lines_purchase_request_id_fkey"
            columns: ["purchase_request_id"]
            isOneToOne: false
            referencedRelation: "pp_purchase_requests"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_order_lines_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "pp_shipment"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_order_lines_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_origin_parcel_items: {
        Row: {
          created_at: string
          id: number
          item_condition: string
          parcel_id: number
          purchase_batch_id: number
          received_qty: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          item_condition?: string
          parcel_id: number
          purchase_batch_id: number
          received_qty?: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          item_condition?: string
          parcel_id?: number
          purchase_batch_id?: number
          received_qty?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_origin_parcel_items_parcel_id_fkey"
            columns: ["parcel_id"]
            isOneToOne: false
            referencedRelation: "pp_origin_parcels"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_origin_parcel_items_purchase_batch_id_fkey"
            columns: ["purchase_batch_id"]
            isOneToOne: false
            referencedRelation: "pp_purchase_batches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_origin_parcel_items_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_origin_parcels: {
        Row: {
          allocated_qty: number
          created_at: string
          dispatched_at: string | null
          estimated_arrival_at: string | null
          id: number
          order_line_id: number
          origin_order_number: string | null
          pp_supplier_group_id: number | null
          purchase_batch_id: number | null
          received_at: string | null
          received_by: string | null
          status: string
          tenant_id: number
          tracking_number: string
          tracking_url: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          allocated_qty?: number
          created_at?: string
          dispatched_at?: string | null
          estimated_arrival_at?: string | null
          id?: number
          order_line_id: number
          origin_order_number?: string | null
          pp_supplier_group_id?: number | null
          purchase_batch_id?: number | null
          received_at?: string | null
          received_by?: string | null
          status?: string
          tenant_id: number
          tracking_number: string
          tracking_url?: string | null
          updated_at?: string
        }
        Update: {
          allocated_qty?: number
          created_at?: string
          dispatched_at?: string | null
          estimated_arrival_at?: string | null
          id?: number
          order_line_id?: number
          origin_order_number?: string | null
          pp_supplier_group_id?: number | null
          purchase_batch_id?: number | null
          received_at?: string | null
          received_by?: string | null
          status?: string
          tenant_id?: number
          tracking_number?: string
          tracking_url?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_origin_parcels_order_line_id_fkey"
            columns: ["order_line_id"]
            isOneToOne: false
            referencedRelation: "pp_order_lines"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_origin_parcels_pp_supplier_group_id_fkey"
            columns: ["pp_supplier_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_origin_parcels_purchase_batch_id_fkey"
            columns: ["purchase_batch_id"]
            isOneToOne: false
            referencedRelation: "pp_purchase_batches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_origin_parcels_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_people_group: {
        Row: {
          created_at: string
          deleted_at: string | null
          id: number
          is_active: boolean
          name: string
          profile_id: number
          profit_rate: number
          tenant_id: number
          type: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          deleted_at?: string | null
          id?: number
          is_active?: boolean
          name: string
          profile_id: number
          profit_rate?: number
          tenant_id: number
          type: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          deleted_at?: string | null
          id?: number
          is_active?: boolean
          name?: string
          profile_id?: number
          profit_rate?: number
          tenant_id?: number
          type?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_people_group_profile_fkey"
            columns: ["tenant_id", "profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["tenant_id", "id"]
          },
          {
            foreignKeyName: "pp_people_group_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_people_group_member: {
        Row: {
          created_at: string
          deleted_at: string | null
          email: string
          id: number
          is_active: boolean
          name: string
          people_group_id: number
          role: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          deleted_at?: string | null
          email: string
          id?: number
          is_active?: boolean
          name: string
          people_group_id: number
          role: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          deleted_at?: string | null
          email?: string
          id?: number
          is_active?: boolean
          name?: string
          people_group_id?: number
          role?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_people_group_member_people_group_id_fkey"
            columns: ["people_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_people_group_member_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_purchase_batches: {
        Row: {
          created_at: string
          currency_code: string
          deleted_at: string | null
          id: number
          order_line_id: number
          order_url: string | null
          origin_order_number: string
          payment_ref: string | null
          placed_qty: number
          pp_supplier_group_id: number
          store_delivery_charge: number
          store_fee_notes: string | null
          store_other_fee: number
          store_tax_amount: number
          tenant_id: number
          tracking_ids: string[]
          tracking_urls: string[]
          uk_lost_qty: number
          uk_refund_qty: number
          updated_at: string
          web_purchase_price: number | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          currency_code?: string
          deleted_at?: string | null
          id?: never
          order_line_id: number
          order_url?: string | null
          origin_order_number: string
          payment_ref?: string | null
          placed_qty: number
          pp_supplier_group_id: number
          store_delivery_charge?: number
          store_fee_notes?: string | null
          store_other_fee?: number
          store_tax_amount?: number
          tenant_id: number
          tracking_ids?: string[]
          tracking_urls?: string[]
          uk_lost_qty?: number
          uk_refund_qty?: number
          updated_at?: string
          web_purchase_price?: number | null
        }
        Update: {
          created_at?: string
          currency_code?: string
          deleted_at?: string | null
          id?: never
          order_line_id?: number
          order_url?: string | null
          origin_order_number?: string
          payment_ref?: string | null
          placed_qty?: number
          pp_supplier_group_id?: number
          store_delivery_charge?: number
          store_fee_notes?: string | null
          store_other_fee?: number
          store_tax_amount?: number
          tenant_id?: number
          tracking_ids?: string[]
          tracking_urls?: string[]
          uk_lost_qty?: number
          uk_refund_qty?: number
          updated_at?: string
          web_purchase_price?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "pp_purchase_batches_currency_code_fkey"
            columns: ["currency_code"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "pp_purchase_batches_order_line_id_fkey"
            columns: ["order_line_id"]
            isOneToOne: false
            referencedRelation: "pp_order_lines"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_purchase_batches_pp_supplier_group_id_fkey"
            columns: ["pp_supplier_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_purchase_batches_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_purchase_requests: {
        Row: {
          bucket_instructions: NonNullable<Json>
          created_at: string
          created_by_member_id: number | null
          deleted_at: string | null
          id: number
          people_group_id: number
          request_number: string | null
          status: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          bucket_instructions?: NonNullable<Json>
          created_at?: string
          created_by_member_id?: number | null
          deleted_at?: string | null
          id?: number
          people_group_id: number
          request_number?: string | null
          status?: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          bucket_instructions?: NonNullable<Json>
          created_at?: string
          created_by_member_id?: number | null
          deleted_at?: string | null
          id?: number
          people_group_id?: number
          request_number?: string | null
          status?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_purchase_requests_created_by_member_id_fkey"
            columns: ["created_by_member_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group_member"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_purchase_requests_people_group_id_fkey"
            columns: ["people_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_purchase_requests_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_report_ap_bill_snapshot: {
        Row: {
          ap_bill_id: number
          currency_code: string
          customer_status_json: NonNullable<Json>
          due_amount: number
          invoice_date: string | null
          invoice_no: string | null
          items_paid: number
          lines_json: NonNullable<Json>
          net_extras_profit: number
          other_paid: number
          paid_amount: number
          pp_supplier_group_id: number | null
          refreshed_at: string
          shipping_paid: number
          status: string
          store_host: string | null
          supplier_name: string | null
          tax_paid: number
          tenant_id: number
          total_amount: number
          total_extras_collected_ar: number
          total_extras_paid: number
        }
        ComputedFields: never
        Insert: {
          ap_bill_id: number
          currency_code?: string
          customer_status_json?: NonNullable<Json>
          due_amount?: number
          invoice_date?: string | null
          invoice_no?: string | null
          items_paid?: number
          lines_json?: NonNullable<Json>
          net_extras_profit?: number
          other_paid?: number
          paid_amount?: number
          pp_supplier_group_id?: number | null
          refreshed_at?: string
          shipping_paid?: number
          status: string
          store_host?: string | null
          supplier_name?: string | null
          tax_paid?: number
          tenant_id: number
          total_amount?: number
          total_extras_collected_ar?: number
          total_extras_paid?: number
        }
        Update: {
          ap_bill_id?: number
          currency_code?: string
          customer_status_json?: NonNullable<Json>
          due_amount?: number
          invoice_date?: string | null
          invoice_no?: string | null
          items_paid?: number
          lines_json?: NonNullable<Json>
          net_extras_profit?: number
          other_paid?: number
          paid_amount?: number
          pp_supplier_group_id?: number | null
          refreshed_at?: string
          shipping_paid?: number
          status?: string
          store_host?: string | null
          supplier_name?: string | null
          tax_paid?: number
          tenant_id?: number
          total_amount?: number
          total_extras_collected_ar?: number
          total_extras_paid?: number
        }
        Relationships: [
          {
            foreignKeyName: "pp_report_ap_bill_snapshot_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_report_customer_snapshot: {
        Row: {
          ap_breakdown_json: NonNullable<Json>
          bills_json: NonNullable<Json>
          bundles_json: NonNullable<Json>
          cargo_billed_bdt: number
          customer_name: string
          due_bdt: number
          items_billed_bdt: number
          items_billed_source: number
          items_count: number
          items_source_cost: number
          paid_bdt: number
          pp_customer_group_id: number
          refreshed_at: string
          store_charges_billed_bdt: number
          store_charges_billed_source: number
          tenant_id: number
          total_billed_bdt: number
          unbilled_store_charges_remaining: number
        }
        ComputedFields: never
        Insert: {
          ap_breakdown_json?: NonNullable<Json>
          bills_json?: NonNullable<Json>
          bundles_json?: NonNullable<Json>
          cargo_billed_bdt?: number
          customer_name: string
          due_bdt?: number
          items_billed_bdt?: number
          items_billed_source?: number
          items_count?: number
          items_source_cost?: number
          paid_bdt?: number
          pp_customer_group_id: number
          refreshed_at?: string
          store_charges_billed_bdt?: number
          store_charges_billed_source?: number
          tenant_id: number
          total_billed_bdt?: number
          unbilled_store_charges_remaining?: number
        }
        Update: {
          ap_breakdown_json?: NonNullable<Json>
          bills_json?: NonNullable<Json>
          bundles_json?: NonNullable<Json>
          cargo_billed_bdt?: number
          customer_name?: string
          due_bdt?: number
          items_billed_bdt?: number
          items_billed_source?: number
          items_count?: number
          items_source_cost?: number
          paid_bdt?: number
          pp_customer_group_id?: number
          refreshed_at?: string
          store_charges_billed_bdt?: number
          store_charges_billed_source?: number
          tenant_id?: number
          total_billed_bdt?: number
          unbilled_store_charges_remaining?: number
        }
        Relationships: [
          {
            foreignKeyName: "pp_report_customer_snapshot_customer_fkey"
            columns: ["pp_customer_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_report_customer_snapshot_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_report_shipment_snapshot: {
        Row: {
          actual_weight_kg: number
          ap_cargo_bdt: number
          ap_extras_bdt: number
          ap_items_bdt: number
          ar_cargo_bdt: number
          ar_extras_bdt: number
          ar_items_bdt: number
          billed_units: number
          billed_weight_kg: number
          bills_json: NonNullable<Json>
          boxed_weight_kg: number
          cargo_partner_name: string | null
          collected_bdt: number
          is_stale: boolean
          lines_json: NonNullable<Json>
          local_received_units: number
          loss_damage_cost_bdt: number
          loss_units: number
          margin_pct: number
          net_profit_bdt: number
          refreshed_at: string | null
          refreshed_by: string | null
          settlement_fx_rate: number
          shipment_code: string
          shipment_id: number
          shipment_name: string
          source_currency: string
          status: string
          tenant_id: number
          total_cost_bdt: number
          total_revenue_bdt: number
          total_units: number
          unbilled_potential_bdt: number
          unbilled_units: number
        }
        ComputedFields: never
        Insert: {
          actual_weight_kg?: number
          ap_cargo_bdt?: number
          ap_extras_bdt?: number
          ap_items_bdt?: number
          ar_cargo_bdt?: number
          ar_extras_bdt?: number
          ar_items_bdt?: number
          billed_units?: number
          billed_weight_kg?: number
          bills_json?: NonNullable<Json>
          boxed_weight_kg?: number
          cargo_partner_name?: string | null
          collected_bdt?: number
          is_stale?: boolean
          lines_json?: NonNullable<Json>
          local_received_units?: number
          loss_damage_cost_bdt?: number
          loss_units?: number
          margin_pct?: number
          net_profit_bdt?: number
          refreshed_at?: string | null
          refreshed_by?: string | null
          settlement_fx_rate?: number
          shipment_code: string
          shipment_id: number
          shipment_name: string
          source_currency?: string
          status: string
          tenant_id: number
          total_cost_bdt?: number
          total_revenue_bdt?: number
          total_units?: number
          unbilled_potential_bdt?: number
          unbilled_units?: number
        }
        Update: {
          actual_weight_kg?: number
          ap_cargo_bdt?: number
          ap_extras_bdt?: number
          ap_items_bdt?: number
          ar_cargo_bdt?: number
          ar_extras_bdt?: number
          ar_items_bdt?: number
          billed_units?: number
          billed_weight_kg?: number
          bills_json?: NonNullable<Json>
          boxed_weight_kg?: number
          cargo_partner_name?: string | null
          collected_bdt?: number
          is_stale?: boolean
          lines_json?: NonNullable<Json>
          local_received_units?: number
          loss_damage_cost_bdt?: number
          loss_units?: number
          margin_pct?: number
          net_profit_bdt?: number
          refreshed_at?: string | null
          refreshed_by?: string | null
          settlement_fx_rate?: number
          shipment_code?: string
          shipment_id?: number
          shipment_name?: string
          source_currency?: string
          status?: string
          tenant_id?: number
          total_cost_bdt?: number
          total_revenue_bdt?: number
          total_units?: number
          unbilled_potential_bdt?: number
          unbilled_units?: number
        }
        Relationships: [
          {
            foreignKeyName: "pp_report_shipment_snapshot_shipment_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "pp_shipment"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_report_shipment_snapshot_tenant_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_report_snapshot_meta: {
        Row: {
          is_stale: boolean
          kpis: NonNullable<Json>
          refreshed_at: string | null
          refreshed_by: string | null
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          is_stale?: boolean
          kpis?: NonNullable<Json>
          refreshed_at?: string | null
          refreshed_by?: string | null
          tenant_id: number
        }
        Update: {
          is_stale?: boolean
          kpis?: NonNullable<Json>
          refreshed_at?: string | null
          refreshed_by?: string | null
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "pp_report_snapshot_meta_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: true
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_shipment: {
        Row: {
          cargo_bill_id: number | null
          created_at: string
          deleted_at: string | null
          id: number
          name: string
          pp_cargo_group_id: number | null
          shipment_code: string
          status: string
          tenant_id: number
          total_weight_kg: number | null
          updated_at: string
          _pp_shipment_to_json: Json | null
        }
        ComputedFields: "_pp_shipment_to_json"
        Insert: {
          cargo_bill_id?: number | null
          created_at?: string
          deleted_at?: string | null
          id?: number
          name: string
          pp_cargo_group_id?: number | null
          shipment_code: string
          status?: string
          tenant_id: number
          total_weight_kg?: number | null
          updated_at?: string
        }
        Update: {
          cargo_bill_id?: number | null
          created_at?: string
          deleted_at?: string | null
          id?: number
          name?: string
          pp_cargo_group_id?: number | null
          shipment_code?: string
          status?: string
          tenant_id?: number
          total_weight_kg?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_shipment_pp_cargo_group_id_fkey"
            columns: ["pp_cargo_group_id"]
            isOneToOne: false
            referencedRelation: "pp_people_group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_shipment_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_shipment_line: {
        Row: {
          cargo_handoff_lost_qty: number
          cargo_received_qty: number
          claim_amount: number | null
          created_at: string
          deleted_at: string | null
          flight_lost_qty: number
          id: number
          liability_party: string | null
          local_damaged_qty: number
          local_lost_qty: number
          local_received_qty: number
          order_line_id: number
          purchase_batch_id: number | null
          qty: number
          returned_to_uk_qty: number
          shipment_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          cargo_handoff_lost_qty?: number
          cargo_received_qty?: number
          claim_amount?: number | null
          created_at?: string
          deleted_at?: string | null
          flight_lost_qty?: number
          id?: number
          liability_party?: string | null
          local_damaged_qty?: number
          local_lost_qty?: number
          local_received_qty?: number
          order_line_id: number
          purchase_batch_id?: number | null
          qty: number
          returned_to_uk_qty?: number
          shipment_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          cargo_handoff_lost_qty?: number
          cargo_received_qty?: number
          claim_amount?: number | null
          created_at?: string
          deleted_at?: string | null
          flight_lost_qty?: number
          id?: number
          liability_party?: string | null
          local_damaged_qty?: number
          local_lost_qty?: number
          local_received_qty?: number
          order_line_id?: number
          purchase_batch_id?: number | null
          qty?: number
          returned_to_uk_qty?: number
          shipment_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_shipment_line_order_line_id_fkey"
            columns: ["order_line_id"]
            isOneToOne: false
            referencedRelation: "pp_order_lines"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_shipment_line_purchase_batch_id_fkey"
            columns: ["purchase_batch_id"]
            isOneToOne: false
            referencedRelation: "pp_purchase_batches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_shipment_line_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "pp_shipment"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_shipment_line_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_stores: {
        Row: {
          created_at: string
          customer_group_ids: number[]
          id: number
          store_code: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_group_ids?: number[]
          id?: number
          store_code: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          customer_group_ids?: number[]
          id?: number
          store_code?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_stores_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      pp_uk_complaints: {
        Row: {
          comment: string | null
          created_at: string
          created_by: string | null
          id: number
          issue_type: string
          liability_party: string | null
          parcel_id: number | null
          purchase_batch_id: number
          qty: number
          refunded_amount: number | null
          resolution: string | null
          resolved_at: string | null
          resolved_by: string | null
          return_status: string | null
          return_tracking_number: string | null
          status: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          comment?: string | null
          created_at?: string
          created_by?: string | null
          id?: number
          issue_type: string
          liability_party?: string | null
          parcel_id?: number | null
          purchase_batch_id: number
          qty: number
          refunded_amount?: number | null
          resolution?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          return_status?: string | null
          return_tracking_number?: string | null
          status?: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          comment?: string | null
          created_at?: string
          created_by?: string | null
          id?: number
          issue_type?: string
          liability_party?: string | null
          parcel_id?: number | null
          purchase_batch_id?: number
          qty?: number
          refunded_amount?: number | null
          resolution?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          return_status?: string | null
          return_tracking_number?: string | null
          status?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pp_uk_complaints_parcel_id_fkey"
            columns: ["parcel_id"]
            isOneToOne: false
            referencedRelation: "pp_origin_parcels"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_uk_complaints_purchase_batch_id_fkey"
            columns: ["purchase_batch_id"]
            isOneToOne: false
            referencedRelation: "pp_purchase_batches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pp_uk_complaints_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      preorder_demand: {
        Row: {
          confirmed_quantity: number
          created_at: string
          delivered_quantity: number
          id: number
          notes: string | null
          open_quantity: number
          placed_quantity: number
          profile_id: number | null
          source_id: number
          source_type: Database["public"]["Enums"]["preorder_demand_source_type"]
          stock_picks: NonNullable<Json>
          tenant_id: number
          updated_at: string
          updated_by_user_id: string | null
          vendor_id: number | null
          vendor_placements: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          confirmed_quantity?: number
          created_at?: string
          delivered_quantity?: number
          id?: never
          notes?: string | null
          open_quantity?: number
          placed_quantity?: number
          profile_id?: number | null
          source_id: number
          source_type: Database["public"]["Enums"]["preorder_demand_source_type"]
          stock_picks?: NonNullable<Json>
          tenant_id: number
          updated_at?: string
          updated_by_user_id?: string | null
          vendor_id?: number | null
          vendor_placements?: NonNullable<Json>
        }
        Update: {
          confirmed_quantity?: number
          created_at?: string
          delivered_quantity?: number
          id?: never
          notes?: string | null
          open_quantity?: number
          placed_quantity?: number
          profile_id?: number | null
          source_id?: number
          source_type?: Database["public"]["Enums"]["preorder_demand_source_type"]
          stock_picks?: NonNullable<Json>
          tenant_id?: number
          updated_at?: string
          updated_by_user_id?: string | null
          vendor_id?: number | null
          vendor_placements?: NonNullable<Json>
        }
        Relationships: [
          {
            foreignKeyName: "preorder_demand_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preorder_demand_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preorder_demand_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      product_based_costing_backlog_items: {
        Row: {
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          last_costing_file_id: number | null
          last_costing_item_id: number | null
          name: string
          note: string | null
          open_quantity: number
          package_weight: number | null
          price_gbp: number | null
          product_code: string | null
          product_id: number
          product_weight: number | null
          profile_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          barcode?: string | null
          created_at?: string
          id?: never
          image_url?: string | null
          last_costing_file_id?: number | null
          last_costing_item_id?: number | null
          name: string
          note?: string | null
          open_quantity: number
          package_weight?: number | null
          price_gbp?: number | null
          product_code?: string | null
          product_id: number
          product_weight?: number | null
          profile_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          barcode?: string | null
          created_at?: string
          id?: never
          image_url?: string | null
          last_costing_file_id?: number | null
          last_costing_item_id?: number | null
          name?: string
          note?: string | null
          open_quantity?: number
          package_weight?: number | null
          price_gbp?: number | null
          product_code?: string | null
          product_id?: number
          product_weight?: number | null
          profile_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_based_costing_backlog_items_last_costing_file_id_fkey"
            columns: ["last_costing_file_id"]
            isOneToOne: false
            referencedRelation: "product_based_costing_files"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_backlog_items_last_costing_item_id_fkey"
            columns: ["last_costing_item_id"]
            isOneToOne: false
            referencedRelation: "product_based_costing_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_backlog_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_backlog_items_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_backlog_items_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      product_based_costing_files: {
        Row: {
          buy_currency_code: string
          buy_currency_id: number
          cargo_rate_kg_gbp: number | null
          conversion_rate: number | null
          created_at: string
          customer_group_id: number | null
          default_shipment_id: number | null
          id: number
          invoice_id: number | null
          market_code: string | null
          name: string | null
          note: string | null
          offer_pricing_mode: Database["public"]["Enums"]["pbc_offer_pricing_mode"]
          profile_id: number | null
          profit_rate: number | null
          sell_currency_code: string
          sell_currency_id: number
          status: string | null
          tenant_id: number | null
          updated_at: string
          vat_rate: number | null
          vendor_charges_distributed_at: string | null
          vendor_charges_distributed_qty: number | null
          vendor_charges_distributed_total: number | null
          vendor_code: string | null
          vendor_id: number | null
          vendor_other_charge: number
          vendor_shipping_charge: number
          vendor_tax_charge: number
        }
        ComputedFields: never
        Insert: {
          buy_currency_code: string
          buy_currency_id: number
          cargo_rate_kg_gbp?: number | null
          conversion_rate?: number | null
          created_at?: string
          customer_group_id?: number | null
          default_shipment_id?: number | null
          id?: number
          invoice_id?: number | null
          market_code?: string | null
          name?: string | null
          note?: string | null
          offer_pricing_mode?: Database["public"]["Enums"]["pbc_offer_pricing_mode"]
          profile_id?: number | null
          profit_rate?: number | null
          sell_currency_code: string
          sell_currency_id: number
          status?: string | null
          tenant_id?: number | null
          updated_at?: string
          vat_rate?: number | null
          vendor_charges_distributed_at?: string | null
          vendor_charges_distributed_qty?: number | null
          vendor_charges_distributed_total?: number | null
          vendor_code?: string | null
          vendor_id?: number | null
          vendor_other_charge?: number
          vendor_shipping_charge?: number
          vendor_tax_charge?: number
        }
        Update: {
          buy_currency_code?: string
          buy_currency_id?: number
          cargo_rate_kg_gbp?: number | null
          conversion_rate?: number | null
          created_at?: string
          customer_group_id?: number | null
          default_shipment_id?: number | null
          id?: number
          invoice_id?: number | null
          market_code?: string | null
          name?: string | null
          note?: string | null
          offer_pricing_mode?: Database["public"]["Enums"]["pbc_offer_pricing_mode"]
          profile_id?: number | null
          profit_rate?: number | null
          sell_currency_code?: string
          sell_currency_id?: number
          status?: string | null
          tenant_id?: number | null
          updated_at?: string
          vat_rate?: number | null
          vendor_charges_distributed_at?: string | null
          vendor_charges_distributed_qty?: number | null
          vendor_charges_distributed_total?: number | null
          vendor_code?: string | null
          vendor_id?: number | null
          vendor_other_charge?: number
          vendor_shipping_charge?: number
          vendor_tax_charge?: number
        }
        Relationships: [
          {
            foreignKeyName: "product_based_costing_files_buy_currency_id_fkey"
            columns: ["buy_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_files_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_files_default_shipment_id_fkey"
            columns: ["default_shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_files_market_code_fkey"
            columns: ["market_code"]
            isOneToOne: false
            referencedRelation: "markets"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "product_based_costing_files_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_files_sell_currency_id_fkey"
            columns: ["sell_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_files_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_files_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      product_based_costing_items: {
        Row: {
          assigned_shipment_id: number | null
          barcode: string | null
          brand: string | null
          confirmed_quantity: number | null
          created_at: string
          id: number
          image_url: string | null
          input_type: string | null
          is_offer_price_manual: boolean
          market_code: string | null
          name: string | null
          net_price_gbp: number | null
          note: string | null
          offer_price: number | null
          package_weight: number | null
          price_gbp: number | null
          product_based_costing_file_id: number | null
          product_code: string | null
          product_id: number | null
          product_weight: number | null
          quantity: number | null
          sort_order: number
          updated_at: string
          vendor_code: string | null
          vendor_id: number | null
          web_link: string | null
        }
        ComputedFields: never
        Insert: {
          assigned_shipment_id?: number | null
          barcode?: string | null
          brand?: string | null
          confirmed_quantity?: number | null
          created_at?: string
          id?: number
          image_url?: string | null
          input_type?: string | null
          is_offer_price_manual?: boolean
          market_code?: string | null
          name?: string | null
          net_price_gbp?: number | null
          note?: string | null
          offer_price?: number | null
          package_weight?: number | null
          price_gbp?: number | null
          product_based_costing_file_id?: number | null
          product_code?: string | null
          product_id?: number | null
          product_weight?: number | null
          quantity?: number | null
          sort_order?: number
          updated_at?: string
          vendor_code?: string | null
          vendor_id?: number | null
          web_link?: string | null
        }
        Update: {
          assigned_shipment_id?: number | null
          barcode?: string | null
          brand?: string | null
          confirmed_quantity?: number | null
          created_at?: string
          id?: number
          image_url?: string | null
          input_type?: string | null
          is_offer_price_manual?: boolean
          market_code?: string | null
          name?: string | null
          net_price_gbp?: number | null
          note?: string | null
          offer_price?: number | null
          package_weight?: number | null
          price_gbp?: number | null
          product_based_costing_file_id?: number | null
          product_code?: string | null
          product_id?: number | null
          product_weight?: number | null
          quantity?: number | null
          sort_order?: number
          updated_at?: string
          vendor_code?: string | null
          vendor_id?: number | null
          web_link?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "fk_product_based_costing_items_product"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_items_assigned_shipment_id_fkey"
            columns: ["assigned_shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_items_product_based_costing_file_id_fkey"
            columns: ["product_based_costing_file_id"]
            isOneToOne: false
            referencedRelation: "product_based_costing_files"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_based_costing_items_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      product_brands: {
        Row: {
          created_at: string
          id: number
          name: string
          tenant_id: number | null
          updated_at: string
          value: string | null
          vendor_code: string | null
          vendor_id: number | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          name: string
          tenant_id?: number | null
          updated_at?: string
          value?: never
          vendor_code?: string | null
          vendor_id?: number | null
        }
        Update: {
          created_at?: string
          id?: number
          name?: string
          tenant_id?: number | null
          updated_at?: string
          value?: never
          vendor_code?: string | null
          vendor_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "product_brands_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_brands_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      product_categories: {
        Row: {
          created_at: string
          id: number
          name: string
          tenant_id: number | null
          updated_at: string
          value: string | null
          vendor_code: string | null
          vendor_id: number | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          name: string
          tenant_id?: number | null
          updated_at?: string
          value?: never
          vendor_code?: string | null
          vendor_id?: number | null
        }
        Update: {
          created_at?: string
          id?: number
          name?: string
          tenant_id?: number | null
          updated_at?: string
          value?: never
          vendor_code?: string | null
          vendor_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "product_categories_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_categories_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      products: {
        Row: {
          available_units: number | null
          barcode: string | null
          batch_code_manufacture_date: string | null
          brand: string | null
          category: string | null
          country_of_origin: string | null
          created_at: string
          expire_date: string | null
          hazardous: boolean | null
          id: number
          image_url: string | null
          inserted_by_tenant_id: number | null
          is_available: boolean | null
          languages: string | null
          list_price_amount: number | null
          list_price_currency_id: number | null
          market_code: string | null
          meta: NonNullable<Json>
          minimum_order_quantity: number | null
          name: string | null
          package_weight: number | null
          pallet_qty: number | null
          product_code: string | null
          product_weight: number | null
          reference_cost_amount: number | null
          reference_cost_currency_id: number | null
          source: string | null
          tenant_id: number | null
          units_per_case: number | null
          updated_at: string
          vendor_code: string | null
          vendor_id: number | null
        }
        ComputedFields: never
        Insert: {
          available_units?: number | null
          barcode?: string | null
          batch_code_manufacture_date?: string | null
          brand?: string | null
          category?: string | null
          country_of_origin?: string | null
          created_at?: string
          expire_date?: string | null
          hazardous?: boolean | null
          id?: number
          image_url?: string | null
          inserted_by_tenant_id?: number | null
          is_available?: boolean | null
          languages?: string | null
          list_price_amount?: number | null
          list_price_currency_id?: number | null
          market_code?: string | null
          meta?: NonNullable<Json>
          minimum_order_quantity?: number | null
          name?: string | null
          package_weight?: number | null
          pallet_qty?: number | null
          product_code?: string | null
          product_weight?: number | null
          reference_cost_amount?: number | null
          reference_cost_currency_id?: number | null
          source?: string | null
          tenant_id?: number | null
          units_per_case?: number | null
          updated_at?: string
          vendor_code?: string | null
          vendor_id?: number | null
        }
        Update: {
          available_units?: number | null
          barcode?: string | null
          batch_code_manufacture_date?: string | null
          brand?: string | null
          category?: string | null
          country_of_origin?: string | null
          created_at?: string
          expire_date?: string | null
          hazardous?: boolean | null
          id?: number
          image_url?: string | null
          inserted_by_tenant_id?: number | null
          is_available?: boolean | null
          languages?: string | null
          list_price_amount?: number | null
          list_price_currency_id?: number | null
          market_code?: string | null
          meta?: NonNullable<Json>
          minimum_order_quantity?: number | null
          name?: string | null
          package_weight?: number | null
          pallet_qty?: number | null
          product_code?: string | null
          product_weight?: number | null
          reference_cost_amount?: number | null
          reference_cost_currency_id?: number | null
          source?: string | null
          tenant_id?: number | null
          units_per_case?: number | null
          updated_at?: string
          vendor_code?: string | null
          vendor_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "products_inserted_by_tenant_id_fkey"
            columns: ["inserted_by_tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_list_price_currency_id_fkey"
            columns: ["list_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_market_code_fkey"
            columns: ["market_code"]
            isOneToOne: false
            referencedRelation: "markets"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "products_reference_cost_currency_id_fkey"
            columns: ["reference_cost_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_vendor_id_fkey"
            columns: ["vendor_id"]
            isOneToOne: false
            referencedRelation: "vendors"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          accent_color: string | null
          address: string | null
          cashbook_enabled: boolean
          created_at: string
          customer_group_id: number | null
          deleted_at: string | null
          email: string | null
          id: number
          is_active: boolean
          is_phone_unique: boolean
          name: string
          operating_tenant_id: number | null
          phone: string | null
          phone_country_code: string
          phone_e164: string | null
          profile_type: Database["public"]["Enums"]["profile_party_type"]
          subject_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          accent_color?: string | null
          address?: string | null
          cashbook_enabled?: boolean
          created_at?: string
          customer_group_id?: number | null
          deleted_at?: string | null
          email?: string | null
          id?: number
          is_active?: boolean
          is_phone_unique?: boolean
          name: string
          operating_tenant_id?: number | null
          phone?: string | null
          phone_country_code?: string
          phone_e164?: string | null
          profile_type?: Database["public"]["Enums"]["profile_party_type"]
          subject_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          accent_color?: string | null
          address?: string | null
          cashbook_enabled?: boolean
          created_at?: string
          customer_group_id?: number | null
          deleted_at?: string | null
          email?: string | null
          id?: number
          is_active?: boolean
          is_phone_unique?: boolean
          name?: string
          operating_tenant_id?: number | null
          phone?: string | null
          phone_country_code?: string
          phone_e164?: string | null
          profile_type?: Database["public"]["Enums"]["profile_party_type"]
          subject_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "profiles_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_operating_tenant_id_fkey"
            columns: ["operating_tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      recipient_profiles: {
        Row: {
          address: string
          addresses: NonNullable<Json>
          created_at: string
          district: string | null
          id: number
          name: string
          phone: string
          secondary_phone: string | null
          tenant_id: number | null
          thana: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          address: string
          addresses?: NonNullable<Json>
          created_at?: string
          district?: string | null
          id?: number
          name: string
          phone: string
          secondary_phone?: string | null
          tenant_id?: number | null
          thana?: string | null
          updated_at?: string
        }
        Update: {
          address?: string
          addresses?: NonNullable<Json>
          created_at?: string
          district?: string | null
          id?: number
          name?: string
          phone?: string
          secondary_phone?: string | null
          tenant_id?: number | null
          thana?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "recipient_profiles_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      sales_invoice_counters: {
        Row: {
          created_at: string
          date_key: string
          invoice_type: Database["public"]["Enums"]["global_invoice_type"]
          last_value: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          date_key: string
          invoice_type: Database["public"]["Enums"]["global_invoice_type"]
          last_value?: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          date_key?: string
          invoice_type?: Database["public"]["Enums"]["global_invoice_type"]
          last_value?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "sales_invoice_counters_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      sales_return_items: {
        Row: {
          created_at: string
          global_stock_id: number | null
          id: number
          invoice_id: number
          invoice_item_id: number
          note: string | null
          quantity: number
          return_charge_amount: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          global_stock_id?: number | null
          id?: number
          invoice_id: number
          invoice_item_id: number
          note?: string | null
          quantity: number
          return_charge_amount?: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          global_stock_id?: number | null
          id?: number
          invoice_id?: number
          invoice_item_id?: number
          note?: string | null
          quantity?: number
          return_charge_amount?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "global_return_items_global_stock_id_fkey"
            columns: ["global_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_return_items_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      security_audit_logs: {
        Row: {
          action: string
          actor_email: string | null
          actor_user_id: string | null
          after_state: Json | null
          before_state: Json | null
          created_at: string
          event_category: string
          id: number
          reason: string | null
          target_id: string | null
          target_table: string
          tenant_id: number | null
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_email?: string | null
          actor_user_id?: string | null
          after_state?: Json | null
          before_state?: Json | null
          created_at?: string
          event_category: string
          id?: never
          reason?: string | null
          target_id?: string | null
          target_table: string
          tenant_id?: number | null
        }
        Update: {
          action?: string
          actor_email?: string | null
          actor_user_id?: string | null
          after_state?: Json | null
          before_state?: Json | null
          created_at?: string
          event_category?: string
          id?: never
          reason?: string | null
          target_id?: string | null
          target_table?: string
          tenant_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "security_audit_logs_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shipment_investments: {
        Row: {
          actual_profit: number
          allocated_cost: number
          computed_profit: number
          cost_share_pct: number | null
          created_at: string
          global_shipment_id: number
          id: number
          invested_amount: number
          investor_id: number
          profit_status: string
          status: Database["public"]["Enums"]["shipment_investment_status"]
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actual_profit?: number
          allocated_cost?: number
          computed_profit?: number
          cost_share_pct?: number | null
          created_at?: string
          global_shipment_id: number
          id?: number
          invested_amount?: number
          investor_id: number
          profit_status?: string
          status?: Database["public"]["Enums"]["shipment_investment_status"]
          tenant_id: number
          updated_at?: string
        }
        Update: {
          actual_profit?: number
          allocated_cost?: number
          computed_profit?: number
          cost_share_pct?: number | null
          created_at?: string
          global_shipment_id?: number
          id?: number
          invested_amount?: number
          investor_id?: number
          profit_status?: string
          status?: Database["public"]["Enums"]["shipment_investment_status"]
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shipment_investments_global_shipment_id_fkey"
            columns: ["global_shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shipment_investments_investor_id_fkey"
            columns: ["investor_id"]
            isOneToOne: false
            referencedRelation: "investors"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shipment_investments_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shipment_items: {
        Row: {
          barcode: string | null
          cost_bdt: number | null
          created_at: string
          id: number
          image_url: string | null
          inspected: boolean
          marker_tag: string | null
          method: string
          name: string | null
          order_id: number | null
          package_weight: number | null
          price_gbp: number | null
          product_code: string | null
          product_id: number | null
          product_weight: number | null
          quantity: number
          receiving_splits: Json | null
          shipment_id: number
          sort_order: number
          source_child_tenant_id: number | null
          source_id: number | null
          source_type: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          barcode?: string | null
          cost_bdt?: number | null
          created_at?: string
          id?: number
          image_url?: string | null
          inspected?: boolean
          marker_tag?: string | null
          method?: string
          name?: string | null
          order_id?: number | null
          package_weight?: number | null
          price_gbp?: number | null
          product_code?: string | null
          product_id?: number | null
          product_weight?: number | null
          quantity?: number
          receiving_splits?: Json | null
          shipment_id: number
          sort_order?: number
          source_child_tenant_id?: number | null
          source_id?: number | null
          source_type?: string | null
          updated_at?: string
        }
        Update: {
          barcode?: string | null
          cost_bdt?: number | null
          created_at?: string
          id?: number
          image_url?: string | null
          inspected?: boolean
          marker_tag?: string | null
          method?: string
          name?: string | null
          order_id?: number | null
          package_weight?: number | null
          price_gbp?: number | null
          product_code?: string | null
          product_id?: number | null
          product_weight?: number | null
          quantity?: number
          receiving_splits?: Json | null
          shipment_id?: number
          sort_order?: number
          source_child_tenant_id?: number | null
          source_id?: number | null
          source_type?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shipment_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shipment_items_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shipment_items_source_child_tenant_id_fkey"
            columns: ["source_child_tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shipment_progress_flow_stages: {
        Row: {
          created_at: string
          flow_id: number
          id: number
          sort_order: number
          tag_id: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          flow_id: number
          id?: number
          sort_order?: number
          tag_id: number
        }
        Update: {
          created_at?: string
          flow_id?: number
          id?: number
          sort_order?: number
          tag_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "shipment_progress_flow_stages_flow_id_fkey"
            columns: ["flow_id"]
            isOneToOne: false
            referencedRelation: "shipment_progress_flows"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shipment_progress_flow_stages_tag_id_fkey"
            columns: ["tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
        ]
      }
      shipment_progress_flows: {
        Row: {
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          name: string
          slug: string
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          is_active?: boolean
          is_default?: boolean
          name: string
          slug: string
          tenant_id: number
        }
        Update: {
          created_at?: string
          id?: number
          is_active?: boolean
          is_default?: boolean
          name?: string
          slug?: string
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "shipment_progress_flows_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shipments: {
        Row: {
          cargo_conversion_rate: number | null
          cargo_rate: number | null
          created_at: string
          id: number
          inventory_added: boolean
          market_code: string | null
          name: string
          product_conversion_rate: number | null
          received_weight: number | null
          shipment_type: string
          status: string
          tenant_id: number
          tenant_shipment_id: number
          transaction_rate: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          cargo_conversion_rate?: number | null
          cargo_rate?: number | null
          created_at?: string
          id?: number
          inventory_added?: boolean
          market_code?: string | null
          name: string
          product_conversion_rate?: number | null
          received_weight?: number | null
          shipment_type?: string
          status?: string
          tenant_id: number
          tenant_shipment_id: number
          transaction_rate?: number | null
          updated_at?: string
        }
        Update: {
          cargo_conversion_rate?: number | null
          cargo_rate?: number | null
          created_at?: string
          id?: number
          inventory_added?: boolean
          market_code?: string | null
          name?: string
          product_conversion_rate?: number | null
          received_weight?: number | null
          shipment_type?: string
          status?: string
          tenant_id?: number
          tenant_shipment_id?: number
          transaction_rate?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shipments_market_code_fkey"
            columns: ["market_code"]
            isOneToOne: false
            referencedRelation: "markets"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "shipments_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_auto_gift_items: {
        Row: {
          created_at: string
          gift_cost_amount: number
          gift_cost_charged_to: string | null
          gift_source: string
          id: number
          is_active: boolean
          product_id: number
          quantity: number
          shop_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          gift_cost_amount?: number
          gift_cost_charged_to?: string | null
          gift_source: string
          id?: never
          is_active?: boolean
          product_id: number
          quantity?: number
          shop_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          gift_cost_amount?: number
          gift_cost_charged_to?: string | null
          gift_source?: string
          id?: never
          is_active?: boolean
          product_id?: number
          quantity?: number
          shop_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_auto_gift_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_auto_gift_items_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_auto_gift_items_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_cart_items: {
        Row: {
          cart_id: number
          created_at: string
          customer_sell_price_amount: number | null
          customer_sell_price_currency_id: number | null
          global_stock_allocation_id: number | null
          global_stock_id: number | null
          grade_tag_id: number | null
          id: number
          image_url: string | null
          listing_id: number | null
          minimum_quantity: number
          name: string
          product_id: number
          quantity: number
          requested_resell_discount_price_amount: number | null
          requested_resell_discount_price_currency_id: number | null
          resell_discount_request_reason: string | null
          resell_discount_requested_at: string | null
          unit_list_price_amount: number | null
          unit_list_price_currency_id: number | null
          unit_minimum_sell_price_amount: number | null
          unit_minimum_sell_price_currency_id: number | null
          unit_sell_price_amount: number | null
          unit_sell_price_currency_id: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          cart_id: number
          created_at?: string
          customer_sell_price_amount?: number | null
          customer_sell_price_currency_id?: number | null
          global_stock_allocation_id?: number | null
          global_stock_id?: number | null
          grade_tag_id?: number | null
          id?: never
          image_url?: string | null
          listing_id?: number | null
          minimum_quantity?: number
          name: string
          product_id: number
          quantity: number
          requested_resell_discount_price_amount?: number | null
          requested_resell_discount_price_currency_id?: number | null
          resell_discount_request_reason?: string | null
          resell_discount_requested_at?: string | null
          unit_list_price_amount?: number | null
          unit_list_price_currency_id?: number | null
          unit_minimum_sell_price_amount?: number | null
          unit_minimum_sell_price_currency_id?: number | null
          unit_sell_price_amount?: number | null
          unit_sell_price_currency_id?: number | null
          updated_at?: string
        }
        Update: {
          cart_id?: number
          created_at?: string
          customer_sell_price_amount?: number | null
          customer_sell_price_currency_id?: number | null
          global_stock_allocation_id?: number | null
          global_stock_id?: number | null
          grade_tag_id?: number | null
          id?: never
          image_url?: string | null
          listing_id?: number | null
          minimum_quantity?: number
          name?: string
          product_id?: number
          quantity?: number
          requested_resell_discount_price_amount?: number | null
          requested_resell_discount_price_currency_id?: number | null
          resell_discount_request_reason?: string | null
          resell_discount_requested_at?: string | null
          unit_list_price_amount?: number | null
          unit_list_price_currency_id?: number | null
          unit_minimum_sell_price_amount?: number | null
          unit_minimum_sell_price_currency_id?: number | null
          unit_sell_price_amount?: number | null
          unit_sell_price_currency_id?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_cart_items_cart_id_fkey"
            columns: ["cart_id"]
            isOneToOne: false
            referencedRelation: "shop_carts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_customer_sell_price_currency_id_fkey"
            columns: ["customer_sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_global_stock_id_fkey"
            columns: ["global_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_grade_tag_id_fkey"
            columns: ["grade_tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "shop_product_listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_requested_resell_discount_price_currency_i_fkey"
            columns: ["requested_resell_discount_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_unit_list_price_currency_id_fkey"
            columns: ["unit_list_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_unit_minimum_sell_price_currency_id_fkey"
            columns: ["unit_minimum_sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_cart_items_unit_sell_price_currency_id_fkey"
            columns: ["unit_sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_carts: {
        Row: {
          can_see_buy_price_snapshot: boolean
          can_see_sell_price_snapshot: boolean
          cod_charge_amount: number
          created_at: string
          customer_group_id: number
          deduct_charges_from_margin: boolean
          deduct_cod_from_margin: boolean
          deduct_delivery_from_margin: boolean
          deduct_packing_from_margin: boolean
          deduct_print_from_margin: boolean
          delivery_charge_amount: number
          delivery_details: NonNullable<Json>
          delivery_instructions: string | null
          discount_amount: number
          id: number
          is_prepaid: boolean
          packing_charge_amount: number
          print_charge_amount: number
          shop_id: number
          status: Database["public"]["Enums"]["shop_cart_status"]
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          can_see_buy_price_snapshot?: boolean
          can_see_sell_price_snapshot?: boolean
          cod_charge_amount?: number
          created_at?: string
          customer_group_id: number
          deduct_charges_from_margin?: boolean
          deduct_cod_from_margin?: boolean
          deduct_delivery_from_margin?: boolean
          deduct_packing_from_margin?: boolean
          deduct_print_from_margin?: boolean
          delivery_charge_amount?: number
          delivery_details?: NonNullable<Json>
          delivery_instructions?: string | null
          discount_amount?: number
          id?: never
          is_prepaid?: boolean
          packing_charge_amount?: number
          print_charge_amount?: number
          shop_id: number
          status?: Database["public"]["Enums"]["shop_cart_status"]
          tenant_id: number
          updated_at?: string
        }
        Update: {
          can_see_buy_price_snapshot?: boolean
          can_see_sell_price_snapshot?: boolean
          cod_charge_amount?: number
          created_at?: string
          customer_group_id?: number
          deduct_charges_from_margin?: boolean
          deduct_cod_from_margin?: boolean
          deduct_delivery_from_margin?: boolean
          deduct_packing_from_margin?: boolean
          deduct_print_from_margin?: boolean
          delivery_charge_amount?: number
          delivery_details?: NonNullable<Json>
          delivery_instructions?: string | null
          discount_amount?: number
          id?: never
          is_prepaid?: boolean
          packing_charge_amount?: number
          print_charge_amount?: number
          shop_id?: number
          status?: Database["public"]["Enums"]["shop_cart_status"]
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_carts_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_carts_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_carts_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_categories: {
        Row: {
          created_at: string
          description: string | null
          icon: string | null
          id: number
          is_active: boolean
          name: string
          slug: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          icon?: string | null
          id?: never
          is_active?: boolean
          name: string
          slug: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          icon?: string | null
          id?: never
          is_active?: boolean
          name?: string
          slug?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_categories_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_customer_group_access: {
        Row: {
          can_add_to_cart: boolean | null
          can_browse: boolean | null
          can_negotiate: boolean | null
          can_place_order: boolean | null
          can_see_buy_price: boolean | null
          can_see_resell_minimum_price: boolean | null
          can_see_sell_price: boolean | null
          can_set_dropship_price: boolean | null
          can_view_quantity: boolean | null
          created_at: string
          credit_limit_amount: number | null
          credit_limit_currency_id: number | null
          customer_group_id: number
          id: number
          price_tier_code: string | null
          shop_id: number
          status: boolean
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          can_add_to_cart?: boolean | null
          can_browse?: boolean | null
          can_negotiate?: boolean | null
          can_place_order?: boolean | null
          can_see_buy_price?: boolean | null
          can_see_resell_minimum_price?: boolean | null
          can_see_sell_price?: boolean | null
          can_set_dropship_price?: boolean | null
          can_view_quantity?: boolean | null
          created_at?: string
          credit_limit_amount?: number | null
          credit_limit_currency_id?: number | null
          customer_group_id: number
          id?: never
          price_tier_code?: string | null
          shop_id: number
          status?: boolean
          updated_at?: string
        }
        Update: {
          can_add_to_cart?: boolean | null
          can_browse?: boolean | null
          can_negotiate?: boolean | null
          can_place_order?: boolean | null
          can_see_buy_price?: boolean | null
          can_see_resell_minimum_price?: boolean | null
          can_see_sell_price?: boolean | null
          can_set_dropship_price?: boolean | null
          can_view_quantity?: boolean | null
          created_at?: string
          credit_limit_amount?: number | null
          credit_limit_currency_id?: number | null
          customer_group_id?: number
          id?: never
          price_tier_code?: string | null
          shop_id?: number
          status?: boolean
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_customer_group_access_credit_limit_currency_id_fkey"
            columns: ["credit_limit_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_customer_group_access_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_customer_group_access_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_customer_stocks: {
        Row: {
          created_at: string
          customer_group_id: number | null
          id: number
          item_label: string | null
          product_id: number | null
          quantity_on_hand: number
          shop_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_group_id?: number | null
          id?: never
          item_label?: string | null
          product_id?: number | null
          quantity_on_hand?: number
          shop_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          customer_group_id?: number | null
          id?: never
          item_label?: string | null
          product_id?: number | null
          quantity_on_hand?: number
          shop_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_customer_stocks_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_customer_stocks_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_customer_stocks_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_customer_stocks_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_listing_group_hides: {
        Row: {
          created_at: string
          customer_group_id: number
          id: number
          listing_id: number
          shop_id: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_group_id: number
          id?: never
          listing_id: number
          shop_id: number
        }
        Update: {
          created_at?: string
          customer_group_id?: number
          id?: never
          listing_id?: number
          shop_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "shop_listing_group_hides_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_listing_group_hides_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "shop_product_listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_listing_group_hides_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_listing_tier_prices: {
        Row: {
          created_at: string
          id: number
          listing_id: number
          sell_price_amount: number
          sell_price_currency_id: number
          shop_id: number
          tenant_id: number
          tier_code: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: never
          listing_id: number
          sell_price_amount: number
          sell_price_currency_id: number
          shop_id: number
          tenant_id: number
          tier_code: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: never
          listing_id?: number
          sell_price_amount?: number
          sell_price_currency_id?: number
          shop_id?: number
          tenant_id?: number
          tier_code?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_listing_tier_prices_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "shop_product_listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_listing_tier_prices_sell_price_currency_id_fkey"
            columns: ["sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_listing_tier_prices_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_listing_tier_prices_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_order_item_stock_picks: {
        Row: {
          created_at: string
          created_by_email: string | null
          global_stock_id: number
          held_stock_id: number | null
          id: number
          order_id: number
          order_item_id: number
          quantity: number
          shipment_id: number
          shipment_item_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by_email?: string | null
          global_stock_id: number
          held_stock_id?: number | null
          id?: never
          order_id: number
          order_item_id: number
          quantity: number
          shipment_id: number
          shipment_item_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by_email?: string | null
          global_stock_id?: number
          held_stock_id?: number | null
          id?: never
          order_id?: number
          order_item_id?: number
          quantity?: number
          shipment_id?: number
          shipment_item_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_order_item_stock_picks_global_stock_id_fkey"
            columns: ["global_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_item_stock_picks_held_stock_id_fkey"
            columns: ["held_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_item_stock_picks_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "shop_orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_item_stock_picks_order_item_id_fkey"
            columns: ["order_item_id"]
            isOneToOne: false
            referencedRelation: "shop_order_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_item_stock_picks_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "global_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_item_stock_picks_shipment_item_id_fkey"
            columns: ["shipment_item_id"]
            isOneToOne: false
            referencedRelation: "global_shipment_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_item_stock_picks_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_order_items: {
        Row: {
          confirmed_quantity: number | null
          cost_price_amount: number | null
          cost_price_currency_id: number | null
          created_at: string
          customer_counter_at: string | null
          customer_decision_at: string | null
          customer_decision_status: string | null
          customer_offer_amount: number | null
          customer_offer_currency_id: number | null
          customer_sell_price_amount: number | null
          customer_sell_price_currency_id: number | null
          final_offer_at: string | null
          final_price_amount: number | null
          final_price_currency_id: number | null
          gift_added_by: string | null
          gift_cost_amount: number
          gift_cost_charged_to: string | null
          gift_source: string | null
          global_stock_allocation_id: number | null
          global_stock_id: number | null
          grade_tag_id: number | null
          id: number
          image_url: string | null
          is_final_offer_manual: boolean
          is_first_offer_manual: boolean
          is_fulfillment_unavailable: boolean
          is_gift: boolean
          listing_id: number | null
          name: string
          negotiation_status: string | null
          order_id: number
          package_weight_gm: number | null
          procurement_pulled: boolean
          product_id: number | null
          product_weight_gm: number | null
          quantity: number
          requested_resell_discount_price_amount: number | null
          requested_resell_discount_price_currency_id: number | null
          resell_discount_request_reason: string | null
          resell_discount_requested_at: string | null
          returned_quantity: number
          shop_customer_stock_id: number | null
          shortfall_quantity: number
          staff_offer_amount: number | null
          staff_offer_at: string | null
          staff_offer_currency_id: number | null
          unavailable_at: string | null
          unavailable_by_email: string | null
          unavailable_reason: string | null
          unit_list_price_amount: number | null
          unit_list_price_currency_id: number | null
          unit_minimum_sell_price_amount: number | null
          unit_minimum_sell_price_currency_id: number | null
          unit_sell_price_amount: number | null
          unit_sell_price_currency_id: number | null
          updated_at: string
          weight_kg: number | null
        }
        ComputedFields: never
        Insert: {
          confirmed_quantity?: number | null
          cost_price_amount?: number | null
          cost_price_currency_id?: number | null
          created_at?: string
          customer_counter_at?: string | null
          customer_decision_at?: string | null
          customer_decision_status?: string | null
          customer_offer_amount?: number | null
          customer_offer_currency_id?: number | null
          customer_sell_price_amount?: number | null
          customer_sell_price_currency_id?: number | null
          final_offer_at?: string | null
          final_price_amount?: number | null
          final_price_currency_id?: number | null
          gift_added_by?: string | null
          gift_cost_amount?: number
          gift_cost_charged_to?: string | null
          gift_source?: string | null
          global_stock_allocation_id?: number | null
          global_stock_id?: number | null
          grade_tag_id?: number | null
          id?: never
          image_url?: string | null
          is_final_offer_manual?: boolean
          is_first_offer_manual?: boolean
          is_fulfillment_unavailable?: boolean
          is_gift?: boolean
          listing_id?: number | null
          name: string
          negotiation_status?: string | null
          order_id: number
          package_weight_gm?: number | null
          procurement_pulled?: boolean
          product_id?: number | null
          product_weight_gm?: number | null
          quantity: number
          requested_resell_discount_price_amount?: number | null
          requested_resell_discount_price_currency_id?: number | null
          resell_discount_request_reason?: string | null
          resell_discount_requested_at?: string | null
          returned_quantity?: number
          shop_customer_stock_id?: number | null
          shortfall_quantity?: number
          staff_offer_amount?: number | null
          staff_offer_at?: string | null
          staff_offer_currency_id?: number | null
          unavailable_at?: string | null
          unavailable_by_email?: string | null
          unavailable_reason?: string | null
          unit_list_price_amount?: number | null
          unit_list_price_currency_id?: number | null
          unit_minimum_sell_price_amount?: number | null
          unit_minimum_sell_price_currency_id?: number | null
          unit_sell_price_amount?: number | null
          unit_sell_price_currency_id?: number | null
          updated_at?: string
          weight_kg?: number | null
        }
        Update: {
          confirmed_quantity?: number | null
          cost_price_amount?: number | null
          cost_price_currency_id?: number | null
          created_at?: string
          customer_counter_at?: string | null
          customer_decision_at?: string | null
          customer_decision_status?: string | null
          customer_offer_amount?: number | null
          customer_offer_currency_id?: number | null
          customer_sell_price_amount?: number | null
          customer_sell_price_currency_id?: number | null
          final_offer_at?: string | null
          final_price_amount?: number | null
          final_price_currency_id?: number | null
          gift_added_by?: string | null
          gift_cost_amount?: number
          gift_cost_charged_to?: string | null
          gift_source?: string | null
          global_stock_allocation_id?: number | null
          global_stock_id?: number | null
          grade_tag_id?: number | null
          id?: never
          image_url?: string | null
          is_final_offer_manual?: boolean
          is_first_offer_manual?: boolean
          is_fulfillment_unavailable?: boolean
          is_gift?: boolean
          listing_id?: number | null
          name?: string
          negotiation_status?: string | null
          order_id?: number
          package_weight_gm?: number | null
          procurement_pulled?: boolean
          product_id?: number | null
          product_weight_gm?: number | null
          quantity?: number
          requested_resell_discount_price_amount?: number | null
          requested_resell_discount_price_currency_id?: number | null
          resell_discount_request_reason?: string | null
          resell_discount_requested_at?: string | null
          returned_quantity?: number
          shop_customer_stock_id?: number | null
          shortfall_quantity?: number
          staff_offer_amount?: number | null
          staff_offer_at?: string | null
          staff_offer_currency_id?: number | null
          unavailable_at?: string | null
          unavailable_by_email?: string | null
          unavailable_reason?: string | null
          unit_list_price_amount?: number | null
          unit_list_price_currency_id?: number | null
          unit_minimum_sell_price_amount?: number | null
          unit_minimum_sell_price_currency_id?: number | null
          unit_sell_price_amount?: number | null
          unit_sell_price_currency_id?: number | null
          updated_at?: string
          weight_kg?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "shop_order_items_cost_price_currency_id_fkey"
            columns: ["cost_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_customer_offer_currency_id_fkey"
            columns: ["customer_offer_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_customer_sell_price_currency_id_fkey"
            columns: ["customer_sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_final_price_currency_id_fkey"
            columns: ["final_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_global_stock_id_fkey"
            columns: ["global_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_grade_tag_id_fkey"
            columns: ["grade_tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_listing_id_fkey"
            columns: ["listing_id"]
            isOneToOne: false
            referencedRelation: "shop_product_listings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "shop_orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_requested_resell_discount_price_currency__fkey"
            columns: ["requested_resell_discount_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_shop_customer_stock_id_fkey"
            columns: ["shop_customer_stock_id"]
            isOneToOne: false
            referencedRelation: "shop_customer_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_staff_offer_currency_id_fkey"
            columns: ["staff_offer_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_unit_list_price_currency_id_fkey"
            columns: ["unit_list_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_unit_minimum_sell_price_currency_id_fkey"
            columns: ["unit_minimum_sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_order_items_unit_sell_price_currency_id_fkey"
            columns: ["unit_sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_orders: {
        Row: {
          allow_open_box: boolean | null
          auto_gifts_applied_at: string | null
          auto_gifts_apply_result: Json | null
          cancel_reason: string | null
          cargo_rate: number | null
          cart_id: number | null
          catalog_manual_price_entry: boolean
          cod_charge_amount: number
          cod_collect_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          conversion_rate: number | null
          courier_awb_number: string | null
          courier_bank_trx_id: string | null
          courier_consignment_id: string | null
          courier_cost_amount: number | null
          courier_name: string | null
          courier_order_ref: string | null
          courier_remittance_ref: string | null
          courier_service_id: string | null
          courier_tracking_number: string | null
          created_at: string
          created_by_email: string
          customer_group_id: number | null
          deduct_charges_from_margin: boolean
          deduct_cod_from_margin: boolean
          deduct_delivery_from_margin: boolean
          deduct_packing_from_margin: boolean
          deduct_print_from_margin: boolean
          deduct_return_charge_from_middle_man: boolean | null
          default_payout_account_info: string | null
          default_payout_account_type: string | null
          default_pickup_address: string | null
          default_pickup_phone: string | null
          default_sender_name: string | null
          delivered_at: string | null
          delivery_charge_amount: number
          delivery_instruction_notes: string | null
          delivery_instructions: string | null
          delivery_zone: string | null
          discount_amount: number
          driver_notes: string | null
          final_offer_rate: number | null
          first_offer_rate: number | null
          fulfilled_at: string | null
          global_invoice_id: number | null
          hidden_from_customer: boolean
          id: number
          is_negotiable_snapshot: boolean
          is_prepaid_snapshot: boolean
          item_category: string | null
          middle_man_reference: string | null
          name: string
          negotiate_round: number
          order_mode_snapshot: Database["public"]["Enums"]["shop_order_mode_enum"]
          order_no: string
          package_weight_band: string | null
          package_weight_kg: number | null
          packing_charge_amount: number
          parcel_description: string | null
          payout_account_info: string | null
          payout_account_type: string | null
          payout_settled_amount: number
          payout_settlement_status: string | null
          pickup_address: string | null
          pickup_phone: string | null
          placed_at: string | null
          placement_scope: string
          print_charge_amount: number
          profile_id: number | null
          profit_basis: string | null
          profit_rate: number | null
          recipient_call_attempt_count: number
          recipient_name: string | null
          recipient_phone: string | null
          recipient_phone_secondary: string | null
          recipient_profile_id: number | null
          recipient_verified_at: string | null
          replacement_of_order_id: number | null
          return_charge_amount: number | null
          return_override_reason: string | null
          return_ref: string | null
          return_sub_state: string | null
          returned_at: string | null
          sender_name: string | null
          shipping_address: string | null
          shipping_district: string | null
          shipping_thana: string | null
          shop_id: number
          shop_type_snapshot: Database["public"]["Enums"]["shop_type_enum"]
          status: Database["public"]["Enums"]["shop_order_status"]
          status_set_at: NonNullable<Json>
          tenant_id: number
          tracking_url: string | null
          updated_at: string
          _shop_order_allows_stock_pick: boolean | null
          build_default_dropship_settlement_charge_lines: Json | null
        }
        ComputedFields:
          | "_shop_order_allows_stock_pick"
          | "build_default_dropship_settlement_charge_lines"
        Insert: {
          allow_open_box?: boolean | null
          auto_gifts_applied_at?: string | null
          auto_gifts_apply_result?: Json | null
          cancel_reason?: string | null
          cargo_rate?: number | null
          cart_id?: number | null
          catalog_manual_price_entry?: boolean
          cod_charge_amount?: number
          cod_collect_amount?: number | null
          collection_source?:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          conversion_rate?: number | null
          courier_awb_number?: string | null
          courier_bank_trx_id?: string | null
          courier_consignment_id?: string | null
          courier_cost_amount?: number | null
          courier_name?: string | null
          courier_order_ref?: string | null
          courier_remittance_ref?: string | null
          courier_service_id?: string | null
          courier_tracking_number?: string | null
          created_at?: string
          created_by_email: string
          customer_group_id?: number | null
          deduct_charges_from_margin?: boolean
          deduct_cod_from_margin?: boolean
          deduct_delivery_from_margin?: boolean
          deduct_packing_from_margin?: boolean
          deduct_print_from_margin?: boolean
          deduct_return_charge_from_middle_man?: boolean | null
          default_payout_account_info?: string | null
          default_payout_account_type?: string | null
          default_pickup_address?: string | null
          default_pickup_phone?: string | null
          default_sender_name?: string | null
          delivered_at?: string | null
          delivery_charge_amount?: number
          delivery_instruction_notes?: string | null
          delivery_instructions?: string | null
          delivery_zone?: string | null
          discount_amount?: number
          driver_notes?: string | null
          final_offer_rate?: number | null
          first_offer_rate?: number | null
          fulfilled_at?: string | null
          global_invoice_id?: number | null
          hidden_from_customer?: boolean
          id?: never
          is_negotiable_snapshot?: boolean
          is_prepaid_snapshot?: boolean
          item_category?: string | null
          middle_man_reference?: string | null
          name: string
          negotiate_round?: number
          order_mode_snapshot: Database["public"]["Enums"]["shop_order_mode_enum"]
          order_no: string
          package_weight_band?: string | null
          package_weight_kg?: number | null
          packing_charge_amount?: number
          parcel_description?: string | null
          payout_account_info?: string | null
          payout_account_type?: string | null
          payout_settled_amount?: number
          payout_settlement_status?: string | null
          pickup_address?: string | null
          pickup_phone?: string | null
          placed_at?: string | null
          placement_scope?: string
          print_charge_amount?: number
          profile_id?: number | null
          profit_basis?: string | null
          profit_rate?: number | null
          recipient_call_attempt_count?: number
          recipient_name?: string | null
          recipient_phone?: string | null
          recipient_phone_secondary?: string | null
          recipient_profile_id?: number | null
          recipient_verified_at?: string | null
          replacement_of_order_id?: number | null
          return_charge_amount?: number | null
          return_override_reason?: string | null
          return_ref?: string | null
          return_sub_state?: string | null
          returned_at?: string | null
          sender_name?: string | null
          shipping_address?: string | null
          shipping_district?: string | null
          shipping_thana?: string | null
          shop_id: number
          shop_type_snapshot: Database["public"]["Enums"]["shop_type_enum"]
          status?: Database["public"]["Enums"]["shop_order_status"]
          status_set_at?: NonNullable<Json>
          tenant_id: number
          tracking_url?: string | null
          updated_at?: string
        }
        Update: {
          allow_open_box?: boolean | null
          auto_gifts_applied_at?: string | null
          auto_gifts_apply_result?: Json | null
          cancel_reason?: string | null
          cargo_rate?: number | null
          cart_id?: number | null
          catalog_manual_price_entry?: boolean
          cod_charge_amount?: number
          cod_collect_amount?: number | null
          collection_source?:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          conversion_rate?: number | null
          courier_awb_number?: string | null
          courier_bank_trx_id?: string | null
          courier_consignment_id?: string | null
          courier_cost_amount?: number | null
          courier_name?: string | null
          courier_order_ref?: string | null
          courier_remittance_ref?: string | null
          courier_service_id?: string | null
          courier_tracking_number?: string | null
          created_at?: string
          created_by_email?: string
          customer_group_id?: number | null
          deduct_charges_from_margin?: boolean
          deduct_cod_from_margin?: boolean
          deduct_delivery_from_margin?: boolean
          deduct_packing_from_margin?: boolean
          deduct_print_from_margin?: boolean
          deduct_return_charge_from_middle_man?: boolean | null
          default_payout_account_info?: string | null
          default_payout_account_type?: string | null
          default_pickup_address?: string | null
          default_pickup_phone?: string | null
          default_sender_name?: string | null
          delivered_at?: string | null
          delivery_charge_amount?: number
          delivery_instruction_notes?: string | null
          delivery_instructions?: string | null
          delivery_zone?: string | null
          discount_amount?: number
          driver_notes?: string | null
          final_offer_rate?: number | null
          first_offer_rate?: number | null
          fulfilled_at?: string | null
          global_invoice_id?: number | null
          hidden_from_customer?: boolean
          id?: never
          is_negotiable_snapshot?: boolean
          is_prepaid_snapshot?: boolean
          item_category?: string | null
          middle_man_reference?: string | null
          name?: string
          negotiate_round?: number
          order_mode_snapshot?: Database["public"]["Enums"]["shop_order_mode_enum"]
          order_no?: string
          package_weight_band?: string | null
          package_weight_kg?: number | null
          packing_charge_amount?: number
          parcel_description?: string | null
          payout_account_info?: string | null
          payout_account_type?: string | null
          payout_settled_amount?: number
          payout_settlement_status?: string | null
          pickup_address?: string | null
          pickup_phone?: string | null
          placed_at?: string | null
          placement_scope?: string
          print_charge_amount?: number
          profile_id?: number | null
          profit_basis?: string | null
          profit_rate?: number | null
          recipient_call_attempt_count?: number
          recipient_name?: string | null
          recipient_phone?: string | null
          recipient_phone_secondary?: string | null
          recipient_profile_id?: number | null
          recipient_verified_at?: string | null
          replacement_of_order_id?: number | null
          return_charge_amount?: number | null
          return_override_reason?: string | null
          return_ref?: string | null
          return_sub_state?: string | null
          returned_at?: string | null
          sender_name?: string | null
          shipping_address?: string | null
          shipping_district?: string | null
          shipping_thana?: string | null
          shop_id?: number
          shop_type_snapshot?: Database["public"]["Enums"]["shop_type_enum"]
          status?: Database["public"]["Enums"]["shop_order_status"]
          status_set_at?: NonNullable<Json>
          tenant_id?: number
          tracking_url?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "fk_shop_orders_courier_service"
            columns: ["courier_service_id"]
            isOneToOne: false
            referencedRelation: "courier_services"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_orders_cart_id_fkey"
            columns: ["cart_id"]
            isOneToOne: false
            referencedRelation: "shop_carts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_orders_customer_group_id_fkey"
            columns: ["customer_group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_orders_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_orders_recipient_profile_id_fkey"
            columns: ["recipient_profile_id"]
            isOneToOne: false
            referencedRelation: "recipient_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_orders_replacement_of_order_id_fkey"
            columns: ["replacement_of_order_id"]
            isOneToOne: false
            referencedRelation: "shop_orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_orders_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_orders_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_pricing_rules: {
        Row: {
          created_at: string
          default_add_quantity: number
          default_show_quantity: boolean
          dropship_markup_percentage: number
          id: number
          is_auto_publish: boolean
          markup_percentage: number
          shop_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          default_add_quantity?: number
          default_show_quantity?: boolean
          dropship_markup_percentage?: number
          id?: never
          is_auto_publish?: boolean
          markup_percentage?: number
          shop_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          default_add_quantity?: number
          default_show_quantity?: boolean
          dropship_markup_percentage?: number
          id?: never
          is_auto_publish?: boolean
          markup_percentage?: number
          shop_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_pricing_rules_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: true
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_pricing_rules_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_product_listings: {
        Row: {
          created_at: string
          display_quantity_override: number | null
          global_stock_allocation_id: number | null
          global_stock_id: number | null
          grade_tag_id: number | null
          id: number
          is_active: boolean
          is_price_locked: boolean
          is_quantity_locked: boolean
          minimum_sell_price_amount: number | null
          minimum_sell_price_currency_id: number | null
          product_id: number
          quantity_override_type: string
          sell_price_amount: number
          sell_price_currency_id: number
          shop_id: number
          show_quantity: boolean | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          display_quantity_override?: number | null
          global_stock_allocation_id?: number | null
          global_stock_id?: number | null
          grade_tag_id?: number | null
          id?: never
          is_active?: boolean
          is_price_locked?: boolean
          is_quantity_locked?: boolean
          minimum_sell_price_amount?: number | null
          minimum_sell_price_currency_id?: number | null
          product_id: number
          quantity_override_type?: string
          sell_price_amount: number
          sell_price_currency_id: number
          shop_id: number
          show_quantity?: boolean | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          display_quantity_override?: number | null
          global_stock_allocation_id?: number | null
          global_stock_id?: number | null
          grade_tag_id?: number | null
          id?: never
          is_active?: boolean
          is_price_locked?: boolean
          is_quantity_locked?: boolean
          minimum_sell_price_amount?: number | null
          minimum_sell_price_currency_id?: number | null
          product_id?: number
          quantity_override_type?: string
          sell_price_amount?: number
          sell_price_currency_id?: number
          shop_id?: number
          show_quantity?: boolean | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_product_listings_global_stock_id_fkey"
            columns: ["global_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_product_listings_grade_tag_id_fkey"
            columns: ["grade_tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_product_listings_minimum_sell_price_currency_id_fkey"
            columns: ["minimum_sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_product_listings_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_product_listings_sell_price_currency_id_fkey"
            columns: ["sell_price_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_product_listings_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_product_listings_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_product_offers: {
        Row: {
          condition_bucket: string
          created_at: string
          id: number
          is_active: boolean
          price: number
          product_id: number
          shop_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          condition_bucket?: string
          created_at?: string
          id?: never
          is_active?: boolean
          price: number
          product_id: number
          shop_id: number
          updated_at?: string
        }
        Update: {
          condition_bucket?: string
          created_at?: string
          id?: never
          is_active?: boolean
          price?: number
          product_id?: number
          shop_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_product_offers_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_product_offers_shop_id_fkey"
            columns: ["shop_id"]
            isOneToOne: false
            referencedRelation: "shops"
            referencedColumns: ["id"]
          },
        ]
      }
      shop_stock_reservations: {
        Row: {
          cart_item_id: number
          created_at: string
          global_stock_allocation_id: number | null
          global_stock_id: number | null
          quantity: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          cart_item_id: number
          created_at?: string
          global_stock_allocation_id?: number | null
          global_stock_id?: number | null
          quantity: number
          updated_at?: string
        }
        Update: {
          cart_item_id?: number
          created_at?: string
          global_stock_allocation_id?: number | null
          global_stock_id?: number | null
          quantity?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "shop_stock_reservations_cart_item_id_fkey"
            columns: ["cart_item_id"]
            isOneToOne: true
            referencedRelation: "shop_cart_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shop_stock_reservations_global_stock_id_fkey"
            columns: ["global_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
        ]
      }
      shops: {
        Row: {
          allow_delivery: boolean
          buy_currency_id: number
          category_ids: number[] | null
          created_at: string
          deduct_charges_from_margin: boolean
          deduct_cod_from_margin: boolean
          deduct_delivery_from_margin: boolean
          deduct_packing_from_margin: boolean
          deduct_print_from_margin: boolean
          deduct_return_charge_from_middle_man: boolean | null
          default_currency_id: number | null
          default_packing_charge_amount: number
          default_print_charge_amount: number
          deleted_at: string | null
          deleted_by: string | null
          description: string | null
          display_quantity_add: number
          global_stock_type_id: number | null
          id: number
          is_active: boolean
          is_negotiable: boolean
          markup_percentage: number
          min_available_units: number
          name: string
          order_mode: Database["public"]["Enums"]["shop_order_mode_enum"]
          pricing_method: string
          quantity_display_mode: string
          sell_currency_id: number
          shop_type: Database["public"]["Enums"]["shop_type_enum"]
          show_stock_quantity: boolean
          slug: string
          tenant_id: number
          updated_at: string
          vendor_code: string | null
          vendor_filters: Json | null
        }
        ComputedFields: never
        Insert: {
          allow_delivery?: boolean
          buy_currency_id: number
          category_ids?: number[] | null
          created_at?: string
          deduct_charges_from_margin?: boolean
          deduct_cod_from_margin?: boolean
          deduct_delivery_from_margin?: boolean
          deduct_packing_from_margin?: boolean
          deduct_print_from_margin?: boolean
          deduct_return_charge_from_middle_man?: boolean | null
          default_currency_id?: number | null
          default_packing_charge_amount?: number
          default_print_charge_amount?: number
          deleted_at?: string | null
          deleted_by?: string | null
          description?: string | null
          display_quantity_add?: number
          global_stock_type_id?: number | null
          id?: never
          is_active?: boolean
          is_negotiable?: boolean
          markup_percentage?: number
          min_available_units?: number
          name: string
          order_mode: Database["public"]["Enums"]["shop_order_mode_enum"]
          pricing_method: string
          quantity_display_mode: string
          sell_currency_id: number
          shop_type: Database["public"]["Enums"]["shop_type_enum"]
          show_stock_quantity?: boolean
          slug: string
          tenant_id: number
          updated_at?: string
          vendor_code?: string | null
          vendor_filters?: Json | null
        }
        Update: {
          allow_delivery?: boolean
          buy_currency_id?: number
          category_ids?: number[] | null
          created_at?: string
          deduct_charges_from_margin?: boolean
          deduct_cod_from_margin?: boolean
          deduct_delivery_from_margin?: boolean
          deduct_packing_from_margin?: boolean
          deduct_print_from_margin?: boolean
          deduct_return_charge_from_middle_man?: boolean | null
          default_currency_id?: number | null
          default_packing_charge_amount?: number
          default_print_charge_amount?: number
          deleted_at?: string | null
          deleted_by?: string | null
          description?: string | null
          display_quantity_add?: number
          global_stock_type_id?: number | null
          id?: never
          is_active?: boolean
          is_negotiable?: boolean
          markup_percentage?: number
          min_available_units?: number
          name?: string
          order_mode?: Database["public"]["Enums"]["shop_order_mode_enum"]
          pricing_method?: string
          quantity_display_mode?: string
          sell_currency_id?: number
          shop_type?: Database["public"]["Enums"]["shop_type_enum"]
          show_stock_quantity?: boolean
          slug?: string
          tenant_id?: number
          updated_at?: string
          vendor_code?: string | null
          vendor_filters?: Json | null
        }
        Relationships: [
          {
            foreignKeyName: "shops_buy_currency_id_fkey"
            columns: ["buy_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shops_default_currency_id_fkey"
            columns: ["default_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shops_sell_currency_id_fkey"
            columns: ["sell_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "shops_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      stock_locations: {
        Row: {
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          is_pickable: boolean
          kind: Database["public"]["Enums"]["stock_location_kind"]
          name: string
          parent_location_id: number | null
          sort_order: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_default?: boolean
          is_pickable?: boolean
          kind?: Database["public"]["Enums"]["stock_location_kind"]
          name: string
          parent_location_id?: number | null
          sort_order?: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_default?: boolean
          is_pickable?: boolean
          kind?: Database["public"]["Enums"]["stock_location_kind"]
          name?: string
          parent_location_id?: number | null
          sort_order?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "stock_locations_parent_location_id_fkey"
            columns: ["parent_location_id"]
            isOneToOne: false
            referencedRelation: "stock_locations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_locations_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      stock_movement_lines: {
        Row: {
          created_at: string
          from_availability:
            | Database["public"]["Enums"]["stock_availability"]
            | null
          from_grade_tag_id: number | null
          from_location_id: number | null
          id: number
          movement_id: number
          quantity: number
          stock_id: number | null
          to_availability:
            | Database["public"]["Enums"]["stock_availability"]
            | null
          to_grade_tag_id: number | null
          to_location_id: number | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          from_availability?:
            | Database["public"]["Enums"]["stock_availability"]
            | null
          from_grade_tag_id?: number | null
          from_location_id?: number | null
          id?: number
          movement_id: number
          quantity: number
          stock_id?: number | null
          to_availability?:
            | Database["public"]["Enums"]["stock_availability"]
            | null
          to_grade_tag_id?: number | null
          to_location_id?: number | null
        }
        Update: {
          created_at?: string
          from_availability?:
            | Database["public"]["Enums"]["stock_availability"]
            | null
          from_grade_tag_id?: number | null
          from_location_id?: number | null
          id?: number
          movement_id?: number
          quantity?: number
          stock_id?: number | null
          to_availability?:
            | Database["public"]["Enums"]["stock_availability"]
            | null
          to_grade_tag_id?: number | null
          to_location_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "stock_movement_lines_from_grade_tag_id_fkey"
            columns: ["from_grade_tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_movement_lines_from_location_id_fkey"
            columns: ["from_location_id"]
            isOneToOne: false
            referencedRelation: "stock_locations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_movement_lines_movement_id_fkey"
            columns: ["movement_id"]
            isOneToOne: false
            referencedRelation: "stock_movements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_movement_lines_stock_id_fkey"
            columns: ["stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_movement_lines_to_grade_tag_id_fkey"
            columns: ["to_grade_tag_id"]
            isOneToOne: false
            referencedRelation: "tags"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_movement_lines_to_location_id_fkey"
            columns: ["to_location_id"]
            isOneToOne: false
            referencedRelation: "stock_locations"
            referencedColumns: ["id"]
          },
        ]
      }
      stock_movements: {
        Row: {
          created_at: string
          created_by_email: string | null
          id: number
          is_posted: boolean
          movement_no: string
          movement_type: Database["public"]["Enums"]["stock_movement_type"]
          notes: string | null
          posted_at: string | null
          reference_id: string | null
          reference_type: string | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by_email?: string | null
          id?: number
          is_posted?: boolean
          movement_no: string
          movement_type: Database["public"]["Enums"]["stock_movement_type"]
          notes?: string | null
          posted_at?: string | null
          reference_id?: string | null
          reference_type?: string | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by_email?: string | null
          id?: number
          is_posted?: boolean
          movement_no?: string
          movement_type?: Database["public"]["Enums"]["stock_movement_type"]
          notes?: string | null
          posted_at?: string | null
          reference_id?: string | null
          reference_type?: string | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "stock_movements_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      stock_physical_count_lines: {
        Row: {
          approved_qty: number | null
          count_id: number
          counted_qty: number | null
          created_at: string
          global_stock_id: number
          id: number
          recount_qty: number | null
          system_qty: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          approved_qty?: number | null
          count_id: number
          counted_qty?: number | null
          created_at?: string
          global_stock_id: number
          id?: number
          recount_qty?: number | null
          system_qty?: number
          updated_at?: string
        }
        Update: {
          approved_qty?: number | null
          count_id?: number
          counted_qty?: number | null
          created_at?: string
          global_stock_id?: number
          id?: number
          recount_qty?: number | null
          system_qty?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "stock_physical_count_lines_count_id_fkey"
            columns: ["count_id"]
            isOneToOne: false
            referencedRelation: "stock_physical_counts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_physical_count_lines_global_stock_id_fkey"
            columns: ["global_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
        ]
      }
      stock_physical_counts: {
        Row: {
          approved_at: string | null
          created_at: string
          created_by_email: string | null
          id: number
          location_id: number | null
          movement_id: number | null
          notes: string | null
          status: Database["public"]["Enums"]["stock_physical_count_status"]
          submitted_at: string | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          approved_at?: string | null
          created_at?: string
          created_by_email?: string | null
          id?: number
          location_id?: number | null
          movement_id?: number | null
          notes?: string | null
          status?: Database["public"]["Enums"]["stock_physical_count_status"]
          submitted_at?: string | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          approved_at?: string | null
          created_at?: string
          created_by_email?: string | null
          id?: number
          location_id?: number | null
          movement_id?: number | null
          notes?: string | null
          status?: Database["public"]["Enums"]["stock_physical_count_status"]
          submitted_at?: string | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "stock_physical_counts_location_id_fkey"
            columns: ["location_id"]
            isOneToOne: false
            referencedRelation: "stock_locations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_physical_counts_movement_id_fkey"
            columns: ["movement_id"]
            isOneToOne: false
            referencedRelation: "stock_movements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stock_physical_counts_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      system_role_templates: {
        Row: {
          action: string
          allowed: boolean
          created_at: string
          id: number
          module_key: string
          role_slug: string
          scope: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          action: string
          allowed: boolean
          created_at?: string
          id?: number
          module_key: string
          role_slug: string
          scope: string
          updated_at?: string
        }
        Update: {
          action?: string
          allowed?: boolean
          created_at?: string
          id?: number
          module_key?: string
          role_slug?: string
          scope?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "system_role_templates_module_key_fkey"
            columns: ["module_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
        ]
      }
      tag_categories: {
        Row: {
          cardinality: string
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_system: boolean
          module_key: string
          name: string
          sort_order: number | null
          tenant_id: number | null
        }
        ComputedFields: never
        Insert: {
          cardinality: string
          code: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          module_key: string
          name: string
          sort_order?: number | null
          tenant_id?: number | null
        }
        Update: {
          cardinality?: string
          code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          module_key?: string
          name?: string
          sort_order?: number | null
          tenant_id?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "tag_categories_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      tags: {
        Row: {
          category_id: number | null
          color: string
          created_at: string
          created_by_email: string
          group_name: string | null
          id: number
          is_active: boolean
          is_system: boolean
          metadata: NonNullable<Json>
          name: string
          slug: string
          sort_order: number | null
          tenant_id: number | null
          type: string
        }
        ComputedFields: never
        Insert: {
          category_id?: number | null
          color?: string
          created_at?: string
          created_by_email?: string
          group_name?: string | null
          id?: number
          is_active?: boolean
          is_system?: boolean
          metadata?: NonNullable<Json>
          name: string
          slug: string
          sort_order?: number | null
          tenant_id?: number | null
          type?: string
        }
        Update: {
          category_id?: number | null
          color?: string
          created_at?: string
          created_by_email?: string
          group_name?: string | null
          id?: number
          is_active?: boolean
          is_system?: boolean
          metadata?: NonNullable<Json>
          name?: string
          slug?: string
          sort_order?: number | null
          tenant_id?: number | null
          type?: string
        }
        Relationships: [
          {
            foreignKeyName: "tags_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "tag_categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tags_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      task_projects: {
        Row: {
          created_at: string
          id: number
          name: string
          slug: string
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          name: string
          slug: string
          tenant_id: number
        }
        Update: {
          created_at?: string
          id?: number
          name?: string
          slug?: string
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "task_projects_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      tasks: {
        Row: {
          assigned_user_ids: string[]
          created_at: string
          created_by: string
          created_by_user_id: string
          deleted_at: string | null
          description: string | null
          due_date: string | null
          entry_type: string
          id: number
          priority: string | null
          project_slug: string | null
          status: string | null
          tenant_id: number
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assigned_user_ids?: string[]
          created_at?: string
          created_by?: string
          created_by_user_id?: string
          deleted_at?: string | null
          description?: string | null
          due_date?: string | null
          entry_type?: string
          id?: number
          priority?: string | null
          project_slug?: string | null
          status?: string | null
          tenant_id: number
          title: string
          updated_at?: string
        }
        Update: {
          assigned_user_ids?: string[]
          created_at?: string
          created_by?: string
          created_by_user_id?: string
          deleted_at?: string | null
          description?: string | null
          due_date?: string | null
          entry_type?: string
          id?: number
          priority?: string | null
          project_slug?: string | null
          status?: string | null
          tenant_id?: number
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tasks_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tasks_tenant_project_slug_fkey"
            columns: ["tenant_id", "project_slug"]
            isOneToOne: false
            referencedRelation: "task_projects"
            referencedColumns: ["tenant_id", "slug"]
          },
        ]
      }
      tenant_data_purge_logs: {
        Row: {
          confirmation_phrase: string
          created_at: string
          deleted_counts: NonNullable<Json>
          executed_by: string | null
          executor_email: string
          id: string
          scope: string
          target_tenant_id: number
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          confirmation_phrase: string
          created_at?: string
          deleted_counts?: NonNullable<Json>
          executed_by?: string | null
          executor_email: string
          id?: string
          scope: string
          target_tenant_id: number
          tenant_id: number
        }
        Update: {
          confirmation_phrase?: string
          created_at?: string
          deleted_counts?: NonNullable<Json>
          executed_by?: string | null
          executor_email?: string
          id?: string
          scope?: string
          target_tenant_id?: number
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "tenant_data_purge_logs_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tenant_data_purge_logs_target_tenant_id_fkey"
            columns: ["target_tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      tenant_module_submodules: {
        Row: {
          created_at: string
          id: number
          is_enabled: boolean
          parent_module_key: string
          submodule_key: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          is_enabled?: boolean
          parent_module_key: string
          submodule_key: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          is_enabled?: boolean
          parent_module_key?: string
          submodule_key?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tenant_module_submodules_parent_module_key_fkey"
            columns: ["parent_module_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
          {
            foreignKeyName: "tenant_module_submodules_submodule_key_fkey"
            columns: ["submodule_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
          {
            foreignKeyName: "tenant_module_submodules_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      tenant_modules: {
        Row: {
          created_at: string
          id: number
          is_active: boolean
          module_key: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          is_active?: boolean
          module_key: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          is_active?: boolean
          module_key?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tenant_modules_module_key_fkey"
            columns: ["module_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
          {
            foreignKeyName: "tenant_modules_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      tenant_permission_versions: {
        Row: {
          tenant_id: number
          updated_at: string
          version: number
        }
        ComputedFields: never
        Insert: {
          tenant_id: number
          updated_at?: string
          version?: number
        }
        Update: {
          tenant_id?: number
          updated_at?: string
          version?: number
        }
        Relationships: [
          {
            foreignKeyName: "tenant_permission_versions_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: true
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      tenant_role_grants: {
        Row: {
          action: string
          allowed: boolean
          created_at: string
          id: number
          module_key: string
          tenant_role_id: number
          updated_at: string
          updated_by_email: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          allowed: boolean
          created_at?: string
          id?: number
          module_key: string
          tenant_role_id: number
          updated_at?: string
          updated_by_email?: string | null
        }
        Update: {
          action?: string
          allowed?: boolean
          created_at?: string
          id?: number
          module_key?: string
          tenant_role_id?: number
          updated_at?: string
          updated_by_email?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "tenant_role_grants_module_key_fkey"
            columns: ["module_key"]
            isOneToOne: false
            referencedRelation: "modules"
            referencedColumns: ["key"]
          },
          {
            foreignKeyName: "tenant_role_grants_tenant_role_id_fkey"
            columns: ["tenant_role_id"]
            isOneToOne: false
            referencedRelation: "tenant_roles"
            referencedColumns: ["id"]
          },
        ]
      }
      tenant_roles: {
        Row: {
          created_at: string
          id: number
          is_active: boolean
          is_admin: boolean
          is_system: boolean
          name: string
          scope: string
          slug: string
          source_app_role: Database["public"]["Enums"]["app_role"] | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          is_active?: boolean
          is_admin?: boolean
          is_system?: boolean
          name: string
          scope: string
          slug: string
          source_app_role?: Database["public"]["Enums"]["app_role"] | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          is_active?: boolean
          is_admin?: boolean
          is_system?: boolean
          name?: string
          scope?: string
          slug?: string
          source_app_role?: Database["public"]["Enums"]["app_role"] | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tenant_roles_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      tenant_scoped_counters: {
        Row: {
          created_at: string
          last_value: number
          scope: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          last_value?: number
          scope: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          last_value?: number
          scope?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tenant_scoped_counters_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      tenants: {
        Row: {
          base_currency_code: string
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number | null
          preference: NonNullable<Json>
          public_domain: string | null
          slug: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          base_currency_code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          name: string
          parent_id?: number | null
          preference?: NonNullable<Json>
          public_domain?: string | null
          slug: string
          updated_at?: string
        }
        Update: {
          base_currency_code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          name?: string
          parent_id?: number | null
          preference?: NonNullable<Json>
          public_domain?: string | null
          slug?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tenants_parent_id_fkey"
            columns: ["parent_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_accounting_ledger: {
        Row: {
          amount: number
          created_at: string
          date: string
          id: number
          inserted_by: string
          note: string | null
          reference_id: number
          source: Database["public"]["Enums"]["thrift_ledger_source"]
          tenant_id: number
          type: Database["public"]["Enums"]["thrift_ledger_type"]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          date?: string
          id?: number
          inserted_by: string
          note?: string | null
          reference_id: number
          source: Database["public"]["Enums"]["thrift_ledger_source"]
          tenant_id: number
          type: Database["public"]["Enums"]["thrift_ledger_type"]
          updated_at?: string
        }
        Update: {
          amount?: number
          created_at?: string
          date?: string
          id?: number
          inserted_by?: string
          note?: string | null
          reference_id?: number
          source?: Database["public"]["Enums"]["thrift_ledger_source"]
          tenant_id?: number
          type?: Database["public"]["Enums"]["thrift_ledger_type"]
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_accounting_ledger_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_barcodes: {
        Row: {
          barcode_id: string
          created_at: string
          id: number
          inserted_by: string
          is_printed: number
          status: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          barcode_id: string
          created_at?: string
          id?: number
          inserted_by: string
          is_printed?: number
          status?: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          barcode_id?: string
          created_at?: string
          id?: number
          inserted_by?: string
          is_printed?: number
          status?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_barcodes_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_boxes: {
        Row: {
          created_at: string
          id: number
          inserted_by: string
          name: string
          received_weight: number | null
          shipment_id: number
          tenant_id: number
          updated_at: string
          weight: number | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          inserted_by: string
          name: string
          received_weight?: number | null
          shipment_id: number
          tenant_id: number
          updated_at?: string
          weight?: number | null
        }
        Update: {
          created_at?: string
          id?: number
          inserted_by?: string
          name?: string
          received_weight?: number | null
          shipment_id?: number
          tenant_id?: number
          updated_at?: string
          weight?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "thrift_boxes_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "thrift_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_boxes_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_categories: {
        Row: {
          created_at: string
          description: string | null
          id: number
          inserted_by: string
          is_global: boolean
          name: string
          tenant_id: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          id?: number
          inserted_by: string
          is_global?: boolean
          name: string
          tenant_id?: number | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          id?: number
          inserted_by?: string
          is_global?: boolean
          name?: string
          tenant_id?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_categories_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_courier_providers: {
        Row: {
          code: string
          country_code: string
          created_at: string
          id: number
          is_active: boolean
          is_system: boolean
          meta: NonNullable<Json>
          name: string
          sort_order: number
          tenant_id: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          country_code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          meta?: NonNullable<Json>
          name: string
          sort_order?: number
          tenant_id?: number | null
          updated_at?: string
        }
        Update: {
          code?: string
          country_code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          meta?: NonNullable<Json>
          name?: string
          sort_order?: number
          tenant_id?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_courier_providers_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_customers: {
        Row: {
          address: string | null
          address_parts: NonNullable<Json>
          created_at: string
          id: number
          inserted_by: string
          name: string
          notes: string | null
          phone: string
          phone_normalized: string
          secondary_phone: string | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          address?: string | null
          address_parts?: NonNullable<Json>
          created_at?: string
          id?: number
          inserted_by: string
          name: string
          notes?: string | null
          phone: string
          phone_normalized: string
          secondary_phone?: string | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          address?: string | null
          address_parts?: NonNullable<Json>
          created_at?: string
          id?: number
          inserted_by?: string
          name?: string
          notes?: string | null
          phone?: string
          phone_normalized?: string
          secondary_phone?: string | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_customers_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_invoice_counters: {
        Row: {
          created_at: string
          last_value: number
          tenant_id: number
          updated_at: string
          year_month: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          last_value?: number
          tenant_id: number
          updated_at?: string
          year_month: string
        }
        Update: {
          created_at?: string
          last_value?: number
          tenant_id?: number
          updated_at?: string
          year_month?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_invoice_counters_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_invoice_items: {
        Row: {
          created_at: string
          id: number
          invoice_id: number
          item_status: Database["public"]["Enums"]["thrift_item_status"]
          landed_unit_cost_at_sale: number
          net_profit: number
          platform_fees: number
          quantity: number
          return_action:
            | Database["public"]["Enums"]["thrift_return_action"]
            | null
          return_cost_charged_to_customer: number
          return_cost_paid_by_shop: number
          return_reason: string | null
          shipping_cost_paid_by_shop: number
          sold_price: number
          stock_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          invoice_id: number
          item_status?: Database["public"]["Enums"]["thrift_item_status"]
          landed_unit_cost_at_sale?: number
          net_profit?: number
          platform_fees?: number
          quantity: number
          return_action?:
            | Database["public"]["Enums"]["thrift_return_action"]
            | null
          return_cost_charged_to_customer?: number
          return_cost_paid_by_shop?: number
          return_reason?: string | null
          shipping_cost_paid_by_shop?: number
          sold_price?: number
          stock_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          invoice_id?: number
          item_status?: Database["public"]["Enums"]["thrift_item_status"]
          landed_unit_cost_at_sale?: number
          net_profit?: number
          platform_fees?: number
          quantity?: number
          return_action?:
            | Database["public"]["Enums"]["thrift_return_action"]
            | null
          return_cost_charged_to_customer?: number
          return_cost_paid_by_shop?: number
          return_reason?: string | null
          shipping_cost_paid_by_shop?: number
          sold_price?: number
          stock_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_invoice_items_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: false
            referencedRelation: "thrift_invoices"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_invoice_items_stock_id_fkey"
            columns: ["stock_id"]
            isOneToOne: false
            referencedRelation: "thrift_stocks"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_invoices: {
        Row: {
          address: string
          cod_charge: number
          created_at: string
          delivery_status: Database["public"]["Enums"]["thrift_delivery_status"]
          id: number
          inserted_by: string
          invoice_number: string
          invoice_print_charge: number
          packing_charge: number
          payment_status: Database["public"]["Enums"]["thrift_payment_status"]
          phone: string
          recipient_name: string
          shipping_charge_customer: number
          tenant_id: number
          total_invoice_amount: number
          transaction_method: Database["public"]["Enums"]["thrift_transaction_method"]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          address: string
          cod_charge?: number
          created_at?: string
          delivery_status?: Database["public"]["Enums"]["thrift_delivery_status"]
          id?: number
          inserted_by: string
          invoice_number: string
          invoice_print_charge?: number
          packing_charge?: number
          payment_status?: Database["public"]["Enums"]["thrift_payment_status"]
          phone: string
          recipient_name: string
          shipping_charge_customer?: number
          tenant_id: number
          total_invoice_amount?: number
          transaction_method: Database["public"]["Enums"]["thrift_transaction_method"]
          updated_at?: string
        }
        Update: {
          address?: string
          cod_charge?: number
          created_at?: string
          delivery_status?: Database["public"]["Enums"]["thrift_delivery_status"]
          id?: number
          inserted_by?: string
          invoice_number?: string
          invoice_print_charge?: number
          packing_charge?: number
          payment_status?: Database["public"]["Enums"]["thrift_payment_status"]
          phone?: string
          recipient_name?: string
          shipping_charge_customer?: number
          tenant_id?: number
          total_invoice_amount?: number
          transaction_method?: Database["public"]["Enums"]["thrift_transaction_method"]
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_invoices_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_pricings: {
        Row: {
          cost_of_goods_sold: number
          created_at: string
          extra_expense_cost: number
          id: number
          inserted_by: string
          is_listed_price_manual: boolean | null
          listed_unit_price: number
          markup_rate_override: number | null
          stock_id: number
          target_price: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          cost_of_goods_sold?: number
          created_at?: string
          extra_expense_cost?: number
          id?: number
          inserted_by: string
          is_listed_price_manual?: boolean | null
          listed_unit_price?: number
          markup_rate_override?: number | null
          stock_id: number
          target_price?: number
          updated_at?: string
        }
        Update: {
          cost_of_goods_sold?: number
          created_at?: string
          extra_expense_cost?: number
          id?: number
          inserted_by?: string
          is_listed_price_manual?: boolean | null
          listed_unit_price?: number
          markup_rate_override?: number | null
          stock_id?: number
          target_price?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_pricings_stock_id_fkey"
            columns: ["stock_id"]
            isOneToOne: true
            referencedRelation: "thrift_stocks"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_return_counters: {
        Row: {
          created_at: string
          last_value: number
          tenant_id: number
          updated_at: string
          year_month: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          last_value?: number
          tenant_id: number
          updated_at?: string
          year_month: string
        }
        Update: {
          created_at?: string
          last_value?: number
          tenant_id?: number
          updated_at?: string
          year_month?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_return_counters_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_sales_invoice_items: {
        Row: {
          created_at: string
          discount_amount: number
          final_price: number
          id: number
          invoice_id: number
          landed_unit_cost_at_sale: number
          net_profit: number
          quantity: number
          sell_price: number
          stock_id: number | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          discount_amount?: number
          final_price?: number
          id?: number
          invoice_id: number
          landed_unit_cost_at_sale?: number
          net_profit?: number
          quantity?: number
          sell_price?: number
          stock_id?: number | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          discount_amount?: number
          final_price?: number
          id?: number
          invoice_id?: number
          landed_unit_cost_at_sale?: number
          net_profit?: number
          quantity?: number
          sell_price?: number
          stock_id?: number | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_sales_invoice_items_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: false
            referencedRelation: "thrift_sales_invoices"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_invoice_items_stock_id_fkey"
            columns: ["stock_id"]
            isOneToOne: false
            referencedRelation: "thrift_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_invoice_items_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_sales_invoices: {
        Row: {
          advance_amount: number
          advance_note: string | null
          close_reason: string | null
          cod_expected: number | null
          cod_fee_amount: number
          cod_fee_paid_by: string | null
          cod_remittance_ref: string | null
          cod_remitted_amount: number | null
          cod_remitted_at: string | null
          courier_amount: number
          courier_cod_amount: number
          courier_paid_by: string | null
          courier_provider: string | null
          courier_provider_id: number | null
          created_at: string
          created_by: string
          customer_address: string | null
          customer_address_parts: NonNullable<Json>
          customer_id: number | null
          customer_name: string | null
          customer_phone: string | null
          customer_secondary_phone: string | null
          date: string
          delivery_status: string | null
          economics_closed_at: string | null
          id: number
          invoice_number: string
          meta: NonNullable<Json>
          notes: string | null
          other_expense_amount: number
          packing_amount: number
          packing_paid_by: string | null
          payment_method: string
          payment_status: string
          return_courier_amount: number
          revert_notes: string | null
          revert_reason: string | null
          reverted_at: string | null
          reverted_by: string | null
          sale_channel: string
          status: string
          tenant_id: number
          total_invoice_amount: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          advance_amount?: number
          advance_note?: string | null
          close_reason?: string | null
          cod_expected?: number | null
          cod_fee_amount?: number
          cod_fee_paid_by?: string | null
          cod_remittance_ref?: string | null
          cod_remitted_amount?: number | null
          cod_remitted_at?: string | null
          courier_amount?: number
          courier_cod_amount?: number
          courier_paid_by?: string | null
          courier_provider?: string | null
          courier_provider_id?: number | null
          created_at?: string
          created_by?: string
          customer_address?: string | null
          customer_address_parts?: NonNullable<Json>
          customer_id?: number | null
          customer_name?: string | null
          customer_phone?: string | null
          customer_secondary_phone?: string | null
          date?: string
          delivery_status?: string | null
          economics_closed_at?: string | null
          id?: number
          invoice_number: string
          meta?: NonNullable<Json>
          notes?: string | null
          other_expense_amount?: number
          packing_amount?: number
          packing_paid_by?: string | null
          payment_method?: string
          payment_status?: string
          return_courier_amount?: number
          revert_notes?: string | null
          revert_reason?: string | null
          reverted_at?: string | null
          reverted_by?: string | null
          sale_channel?: string
          status?: string
          tenant_id: number
          total_invoice_amount?: number
          updated_at?: string
        }
        Update: {
          advance_amount?: number
          advance_note?: string | null
          close_reason?: string | null
          cod_expected?: number | null
          cod_fee_amount?: number
          cod_fee_paid_by?: string | null
          cod_remittance_ref?: string | null
          cod_remitted_amount?: number | null
          cod_remitted_at?: string | null
          courier_amount?: number
          courier_cod_amount?: number
          courier_paid_by?: string | null
          courier_provider?: string | null
          courier_provider_id?: number | null
          created_at?: string
          created_by?: string
          customer_address?: string | null
          customer_address_parts?: NonNullable<Json>
          customer_id?: number | null
          customer_name?: string | null
          customer_phone?: string | null
          customer_secondary_phone?: string | null
          date?: string
          delivery_status?: string | null
          economics_closed_at?: string | null
          id?: number
          invoice_number?: string
          meta?: NonNullable<Json>
          notes?: string | null
          other_expense_amount?: number
          packing_amount?: number
          packing_paid_by?: string | null
          payment_method?: string
          payment_status?: string
          return_courier_amount?: number
          revert_notes?: string | null
          revert_reason?: string | null
          reverted_at?: string | null
          reverted_by?: string | null
          sale_channel?: string
          status?: string
          tenant_id?: number
          total_invoice_amount?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_sales_invoices_courier_provider_id_fkey"
            columns: ["courier_provider_id"]
            isOneToOne: false
            referencedRelation: "thrift_courier_providers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_invoices_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "thrift_customers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_invoices_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_sales_pnl_lines: {
        Row: {
          allocated_fees_total: number
          allocated_return_courier: number
          allocated_shop_cod_fee: number
          allocated_shop_delivery: number
          allocated_shop_packing: number
          cogs_is_loss: boolean
          created_at: string
          event_at: string
          event_date: string
          id: number
          inbound_shipment_id: number
          invoice_id: number
          invoice_item_id: number
          outcome: string
          quantity: number
          return_id: number | null
          sell_amount: number
          stock_id: number
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          allocated_fees_total?: number
          allocated_return_courier?: number
          allocated_shop_cod_fee?: number
          allocated_shop_delivery?: number
          allocated_shop_packing?: number
          cogs_is_loss?: boolean
          created_at?: string
          event_at?: string
          event_date?: string
          id?: number
          inbound_shipment_id: number
          invoice_id: number
          invoice_item_id: number
          outcome: string
          quantity?: number
          return_id?: number | null
          sell_amount?: number
          stock_id: number
          tenant_id: number
          updated_at?: string
        }
        Update: {
          allocated_fees_total?: number
          allocated_return_courier?: number
          allocated_shop_cod_fee?: number
          allocated_shop_delivery?: number
          allocated_shop_packing?: number
          cogs_is_loss?: boolean
          created_at?: string
          event_at?: string
          event_date?: string
          id?: number
          inbound_shipment_id?: number
          invoice_id?: number
          invoice_item_id?: number
          outcome?: string
          quantity?: number
          return_id?: number | null
          sell_amount?: number
          stock_id?: number
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_sales_pnl_lines_inbound_shipment_id_fkey"
            columns: ["inbound_shipment_id"]
            isOneToOne: false
            referencedRelation: "thrift_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_pnl_lines_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: false
            referencedRelation: "thrift_sales_invoices"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_pnl_lines_invoice_item_id_fkey"
            columns: ["invoice_item_id"]
            isOneToOne: true
            referencedRelation: "thrift_sales_invoice_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_pnl_lines_return_id_fkey"
            columns: ["return_id"]
            isOneToOne: false
            referencedRelation: "thrift_sales_returns"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_pnl_lines_stock_id_fkey"
            columns: ["stock_id"]
            isOneToOne: false
            referencedRelation: "thrift_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_pnl_lines_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_sales_return_items: {
        Row: {
          condition: string
          created_at: string
          id: number
          invoice_item_id: number
          quantity: number
          refund_amount: number
          return_id: number
          stock_id: number
          tenant_id: number
        }
        ComputedFields: never
        Insert: {
          condition: string
          created_at?: string
          id?: number
          invoice_item_id: number
          quantity?: number
          refund_amount?: number
          return_id: number
          stock_id: number
          tenant_id: number
        }
        Update: {
          condition?: string
          created_at?: string
          id?: number
          invoice_item_id?: number
          quantity?: number
          refund_amount?: number
          return_id?: number
          stock_id?: number
          tenant_id?: number
        }
        Relationships: [
          {
            foreignKeyName: "thrift_sales_return_items_invoice_item_id_fkey"
            columns: ["invoice_item_id"]
            isOneToOne: true
            referencedRelation: "thrift_sales_invoice_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_return_items_return_id_fkey"
            columns: ["return_id"]
            isOneToOne: false
            referencedRelation: "thrift_sales_returns"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_return_items_stock_id_fkey"
            columns: ["stock_id"]
            isOneToOne: false
            referencedRelation: "thrift_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_return_items_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_sales_returns: {
        Row: {
          created_at: string
          created_by: string
          id: number
          invoice_id: number
          notes: string | null
          refund_amount: number
          return_courier_amount: number
          return_number: string
          status: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string
          id?: number
          invoice_id: number
          notes?: string | null
          refund_amount?: number
          return_courier_amount?: number
          return_number: string
          status?: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by?: string
          id?: number
          invoice_id?: number
          notes?: string | null
          refund_amount?: number
          return_courier_amount?: number
          return_number?: string
          status?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_sales_returns_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: false
            referencedRelation: "thrift_sales_invoices"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_sales_returns_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_settings: {
        Row: {
          created_at: string
          default_origin_unit_price: number
          hand_tag_unit_cost: number | null
          hand_tag_unit_currency_id: number | null
          marketing_tag_config: NonNullable<Json>
          return_window_days: number
          sticker_unit_cost: number | null
          sticker_unit_currency_id: number | null
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          default_origin_unit_price?: number
          hand_tag_unit_cost?: number | null
          hand_tag_unit_currency_id?: number | null
          marketing_tag_config?: NonNullable<Json>
          return_window_days?: number
          sticker_unit_cost?: number | null
          sticker_unit_currency_id?: number | null
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          default_origin_unit_price?: number
          hand_tag_unit_cost?: number | null
          hand_tag_unit_currency_id?: number | null
          marketing_tag_config?: NonNullable<Json>
          return_window_days?: number
          sticker_unit_cost?: number | null
          sticker_unit_currency_id?: number | null
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_settings_hand_tag_unit_currency_id_fkey"
            columns: ["hand_tag_unit_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_settings_sticker_unit_currency_id_fkey"
            columns: ["sticker_unit_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_settings_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: true
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_shelves: {
        Row: {
          created_at: string
          id: number
          inserted_by: string
          location_bay: string | null
          name: string
          shelf_code: string
          tenant_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: number
          inserted_by: string
          location_bay?: string | null
          name: string
          shelf_code: string
          tenant_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: number
          inserted_by?: string
          location_bay?: string | null
          name?: string
          shelf_code?: string
          tenant_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_shelves_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_shipments: {
        Row: {
          cargo_conversion_rate: number | null
          cargo_rate: number | null
          cost_currency_id: number
          created_at: string
          default_markup_rate: number | null
          id: number
          inserted_by: string
          labor_total_cost: number | null
          marketing_tag_config: NonNullable<Json>
          name: string
          product_conversion_rate: number | null
          purchase_currency_id: number
          tenant_id: number
          total_cargo_weight_kg: number | null
          transportation_total_cost: number | null
          updated_at: string
          washing_total_cost: number | null
        }
        ComputedFields: never
        Insert: {
          cargo_conversion_rate?: number | null
          cargo_rate?: number | null
          cost_currency_id: number
          created_at?: string
          default_markup_rate?: number | null
          id?: number
          inserted_by: string
          labor_total_cost?: number | null
          marketing_tag_config?: NonNullable<Json>
          name: string
          product_conversion_rate?: number | null
          purchase_currency_id: number
          tenant_id: number
          total_cargo_weight_kg?: number | null
          transportation_total_cost?: number | null
          updated_at?: string
          washing_total_cost?: number | null
        }
        Update: {
          cargo_conversion_rate?: number | null
          cargo_rate?: number | null
          cost_currency_id?: number
          created_at?: string
          default_markup_rate?: number | null
          id?: number
          inserted_by?: string
          labor_total_cost?: number | null
          marketing_tag_config?: NonNullable<Json>
          name?: string
          product_conversion_rate?: number | null
          purchase_currency_id?: number
          tenant_id?: number
          total_cargo_weight_kg?: number | null
          transportation_total_cost?: number | null
          updated_at?: string
          washing_total_cost?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "thrift_shipments_cost_currency_id_fkey"
            columns: ["cost_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_shipments_purchase_currency_id_fkey"
            columns: ["purchase_currency_id"]
            isOneToOne: false
            referencedRelation: "global_currencies"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_shipments_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_stock_images: {
        Row: {
          created_at: string
          drive_file_id: string | null
          id: number
          image_url: string
          inserted_by: string
          is_primary: boolean
          stock_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          drive_file_id?: string | null
          id?: number
          image_url: string
          inserted_by: string
          is_primary?: boolean
          stock_id: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          drive_file_id?: string | null
          id?: number
          image_url?: string
          inserted_by?: string
          is_primary?: boolean
          stock_id?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_stock_images_stock_id_fkey"
            columns: ["stock_id"]
            isOneToOne: false
            referencedRelation: "thrift_stocks"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_stock_measurements: {
        Row: {
          arm_circumference_in: number | null
          bust_in: number | null
          closure_type: string | null
          created_at: string
          dress_style: string | null
          fabric_stretch: string | null
          hem_width_in: number | null
          hips_in: number | null
          inserted_by: string
          length_in: number | null
          lining: boolean | null
          measurement_notes: string | null
          neck_opening_in: number | null
          neckline: string | null
          shoulder_width_in: number | null
          sleeve_length_in: number | null
          sleeve_type: string | null
          stock_id: number
          tenant_id: number
          updated_at: string
          waist_in: number | null
        }
        ComputedFields: never
        Insert: {
          arm_circumference_in?: number | null
          bust_in?: number | null
          closure_type?: string | null
          created_at?: string
          dress_style?: string | null
          fabric_stretch?: string | null
          hem_width_in?: number | null
          hips_in?: number | null
          inserted_by?: string
          length_in?: number | null
          lining?: boolean | null
          measurement_notes?: string | null
          neck_opening_in?: number | null
          neckline?: string | null
          shoulder_width_in?: number | null
          sleeve_length_in?: number | null
          sleeve_type?: string | null
          stock_id: number
          tenant_id: number
          updated_at?: string
          waist_in?: number | null
        }
        Update: {
          arm_circumference_in?: number | null
          bust_in?: number | null
          closure_type?: string | null
          created_at?: string
          dress_style?: string | null
          fabric_stretch?: string | null
          hem_width_in?: number | null
          hips_in?: number | null
          inserted_by?: string
          length_in?: number | null
          lining?: boolean | null
          measurement_notes?: string | null
          neck_opening_in?: number | null
          neckline?: string | null
          shoulder_width_in?: number | null
          sleeve_length_in?: number | null
          sleeve_type?: string | null
          stock_id?: number
          tenant_id?: number
          updated_at?: string
          waist_in?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "thrift_stock_measurements_stock_id_fkey"
            columns: ["stock_id"]
            isOneToOne: true
            referencedRelation: "thrift_stocks"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_stocks: {
        Row: {
          additional_charges_cost: number | null
          barcode: string | null
          box_id: number | null
          brand_name: string | null
          category_id: number | null
          color: string | null
          condition: Database["public"]["Enums"]["thrift_condition"] | null
          created_at: string
          deleted_at: string | null
          deleted_by: string | null
          extra_origin_unit_price: number | null
          extra_weight: number | null
          held_at: string | null
          held_by: string | null
          held_for_name: string | null
          held_for_phone: string | null
          held_for_phone_normalized: string | null
          hold_expires_at: string | null
          hold_note: string | null
          id: number
          inserted_by: string
          name: string | null
          note: string | null
          origin_unit_price: number | null
          product_weight: number | null
          quantity: number
          section: Database["public"]["Enums"]["thrift_section"] | null
          shelf_id: number | null
          shipment_id: number
          size: string | null
          status: Database["public"]["Enums"]["thrift_stock_status"]
          stock_type: Database["public"]["Enums"]["thrift_stock_type"]
          tenant_id: number
          type_id: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          additional_charges_cost?: number | null
          barcode?: string | null
          box_id?: number | null
          brand_name?: string | null
          category_id?: number | null
          color?: string | null
          condition?: Database["public"]["Enums"]["thrift_condition"] | null
          created_at?: string
          deleted_at?: string | null
          deleted_by?: string | null
          extra_origin_unit_price?: number | null
          extra_weight?: number | null
          held_at?: string | null
          held_by?: string | null
          held_for_name?: string | null
          held_for_phone?: string | null
          held_for_phone_normalized?: string | null
          hold_expires_at?: string | null
          hold_note?: string | null
          id?: number
          inserted_by: string
          name?: string | null
          note?: string | null
          origin_unit_price?: number | null
          product_weight?: number | null
          quantity?: number
          section?: Database["public"]["Enums"]["thrift_section"] | null
          shelf_id?: number | null
          shipment_id: number
          size?: string | null
          status?: Database["public"]["Enums"]["thrift_stock_status"]
          stock_type?: Database["public"]["Enums"]["thrift_stock_type"]
          tenant_id: number
          type_id?: number | null
          updated_at?: string
        }
        Update: {
          additional_charges_cost?: number | null
          barcode?: string | null
          box_id?: number | null
          brand_name?: string | null
          category_id?: number | null
          color?: string | null
          condition?: Database["public"]["Enums"]["thrift_condition"] | null
          created_at?: string
          deleted_at?: string | null
          deleted_by?: string | null
          extra_origin_unit_price?: number | null
          extra_weight?: number | null
          held_at?: string | null
          held_by?: string | null
          held_for_name?: string | null
          held_for_phone?: string | null
          held_for_phone_normalized?: string | null
          hold_expires_at?: string | null
          hold_note?: string | null
          id?: number
          inserted_by?: string
          name?: string | null
          note?: string | null
          origin_unit_price?: number | null
          product_weight?: number | null
          quantity?: number
          section?: Database["public"]["Enums"]["thrift_section"] | null
          shelf_id?: number | null
          shipment_id?: number
          size?: string | null
          status?: Database["public"]["Enums"]["thrift_stock_status"]
          stock_type?: Database["public"]["Enums"]["thrift_stock_type"]
          tenant_id?: number
          type_id?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_stocks_box_id_fkey"
            columns: ["box_id"]
            isOneToOne: false
            referencedRelation: "thrift_boxes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_stocks_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "thrift_categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_stocks_shelf_id_fkey"
            columns: ["shelf_id"]
            isOneToOne: false
            referencedRelation: "thrift_shelves"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_stocks_shipment_id_fkey"
            columns: ["shipment_id"]
            isOneToOne: false
            referencedRelation: "thrift_shipments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_stocks_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "thrift_stocks_type_id_fkey"
            columns: ["type_id"]
            isOneToOne: false
            referencedRelation: "thrift_types"
            referencedColumns: ["id"]
          },
        ]
      }
      thrift_types: {
        Row: {
          created_at: string
          description: string | null
          icon: string | null
          id: number
          inserted_by: string
          is_global: boolean
          name: string
          tenant_id: number | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          icon?: string | null
          id?: number
          inserted_by: string
          is_global?: boolean
          name: string
          tenant_id?: number | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          icon?: string | null
          id?: number
          inserted_by?: string
          is_global?: boolean
          name?: string
          tenant_id?: number | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "thrift_types_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      units_of_measure: {
        Row: {
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_system: boolean
          name: string
          sort_order: number
          symbol: string | null
          unit_type: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          name: string
          sort_order?: number
          symbol?: string | null
          unit_type: string
          updated_at?: string
        }
        Update: {
          code?: string
          created_at?: string
          id?: number
          is_active?: boolean
          is_system?: boolean
          name?: string
          sort_order?: number
          symbol?: string | null
          unit_type?: string
          updated_at?: string
        }
        Relationships: []
      }
      user_notification_preferences: {
        Row: {
          channel_email: boolean
          channel_push: boolean
          channel_telegram: boolean
          event_preferences: NonNullable<Json>
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          channel_email?: boolean
          channel_push?: boolean
          channel_telegram?: boolean
          event_preferences?: NonNullable<Json>
          updated_at?: string
          user_id: string
        }
        Update: {
          channel_email?: boolean
          channel_push?: boolean
          channel_telegram?: boolean
          event_preferences?: NonNullable<Json>
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      user_push_subscriptions: {
        Row: {
          created_at: string
          fcm_token: string
          id: string
          last_used_at: string | null
          platform: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          fcm_token: string
          id?: string
          last_used_at?: string | null
          platform?: string
          user_id: string
        }
        Update: {
          created_at?: string
          fcm_token?: string
          id?: string
          last_used_at?: string | null
          platform?: string
          user_id?: string
        }
        Relationships: []
      }
      vendors: {
        Row: {
          address: string | null
          code: string
          created_at: string
          email: string | null
          id: number
          is_default: boolean
          market_code: string
          name: string
          phone: string | null
          tenant_id: number | null
          updated_at: string
          website: string | null
        }
        ComputedFields: never
        Insert: {
          address?: string | null
          code: string
          created_at?: string
          email?: string | null
          id?: number
          is_default?: boolean
          market_code: string
          name: string
          phone?: string | null
          tenant_id?: number | null
          updated_at?: string
          website?: string | null
        }
        Update: {
          address?: string | null
          code?: string
          created_at?: string
          email?: string | null
          id?: number
          is_default?: boolean
          market_code?: string
          name?: string
          phone?: string | null
          tenant_id?: number | null
          updated_at?: string
          website?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "vendors_market_code_fkey"
            columns: ["market_code"]
            isOneToOne: false
            referencedRelation: "markets"
            referencedColumns: ["code"]
          },
          {
            foreignKeyName: "vendors_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      bill_lines: {
        Row: {
          assigned_child_tenant_id: number | null
          barcode_snapshot: string | null
          books_amount: number | null
          created_at: string | null
          currency_code: string | null
          global_stock_id: number | null
          id: number | null
          invoice_id: number | null
          line_discount_amount: number | null
          line_kind: string | null
          line_meta: Json | null
          line_total_amount: number | null
          name_snapshot: string | null
          product_code_snapshot: string | null
          product_id: number | null
          quantity: number | null
          return_quantity: number | null
          sell_price_amount: number | null
          shipment_item_id: number | null
          tenant_id: number | null
          updated_at: string | null
          _bill_line_global_stock_id: number | null
        }
        ComputedFields: "_bill_line_global_stock_id"
        Relationships: []
      }
      bills: {
        Row: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
          is_dropship_courier_ar_bill: boolean | null
        }
        ComputedFields: "is_dropship_courier_ar_bill"
        Insert: {
          ap_kind?: never
          ap_shipment_id?: never
          books_exchange_rate?: never
          channel_meta?: never
          charges_amount?: never
          collection_source?: never
          created_at?: string | null
          created_by?: string | null
          currency_code?: never
          discount_amount?: never
          document_kind?: never
          due_amount?: number | null
          due_date?: string | null
          from_profile_id?: number | null
          id?: number | null
          invoice_date?: never
          invoice_no?: never
          invoice_status?: never
          invoice_type?: never
          issued_by_tenant_id?: number | null
          note?: string | null
          paid_amount?: never
          parent_bill_id?: number | null
          payment_status?: never
          print_charge?: never
          profile_id?: never
          recipient_address?: never
          recipient_name?: never
          recipient_phone?: never
          recipient_profile_id?: never
          retail_billing_mode?: never
          settlement_kind?: never
          shipping_charge?: never
          shop_order_id?: never
          source_id?: string | null
          source_key?: string | null
          source_type?: string | null
          subtotal_amount?: never
          tenant_id?: number | null
          to_profile_id?: number | null
          total_amount?: number | null
          txn_currency_code?: never
          txn_total_amount?: never
          updated_at?: string | null
          wrapping_charge?: never
          written_off_amount?: never
        }
        Update: {
          ap_kind?: never
          ap_shipment_id?: never
          books_exchange_rate?: never
          channel_meta?: never
          charges_amount?: never
          collection_source?: never
          created_at?: string | null
          created_by?: string | null
          currency_code?: never
          discount_amount?: never
          document_kind?: never
          due_amount?: number | null
          due_date?: string | null
          from_profile_id?: number | null
          id?: number | null
          invoice_date?: never
          invoice_no?: never
          invoice_status?: never
          invoice_type?: never
          issued_by_tenant_id?: number | null
          note?: string | null
          paid_amount?: never
          parent_bill_id?: number | null
          payment_status?: never
          print_charge?: never
          profile_id?: never
          recipient_address?: never
          recipient_name?: never
          recipient_phone?: never
          recipient_profile_id?: never
          retail_billing_mode?: never
          settlement_kind?: never
          shipping_charge?: never
          shop_order_id?: never
          source_id?: string | null
          source_key?: string | null
          source_type?: string | null
          subtotal_amount?: never
          tenant_id?: number | null
          to_profile_id?: number | null
          total_amount?: number | null
          txn_currency_code?: never
          txn_total_amount?: never
          updated_at?: string | null
          wrapping_charge?: never
          written_off_amount?: never
        }
        Relationships: []
      }
      global_invoice_items: {
        Row: {
          assigned_child_tenant_id: number | null
          barcode_snapshot: string | null
          books_amount: number | null
          created_at: string | null
          currency_code: string | null
          global_stock_id: number | null
          id: number | null
          invoice_id: number | null
          line_discount_amount: number | null
          line_kind: string | null
          line_meta: Json | null
          line_total_amount: number | null
          name_snapshot: string | null
          product_code_snapshot: string | null
          product_id: number | null
          quantity: number | null
          return_quantity: number | null
          sell_price_amount: number | null
          shipment_item_id: number | null
          tenant_id: number | null
          updated_at: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      global_return_items: {
        Row: {
          created_at: string | null
          global_stock_id: number | null
          id: number | null
          invoice_id: number | null
          invoice_item_id: number | null
          note: string | null
          quantity: number | null
          return_charge_amount: number | null
          tenant_id: number | null
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          global_stock_id?: number | null
          id?: number | null
          invoice_id?: number | null
          invoice_item_id?: number | null
          note?: string | null
          quantity?: number | null
          return_charge_amount?: number | null
          tenant_id?: number | null
          updated_at?: string | null
        }
        Update: {
          created_at?: string | null
          global_stock_id?: number | null
          id?: number | null
          invoice_id?: number | null
          invoice_item_id?: number | null
          note?: string | null
          quantity?: number | null
          return_charge_amount?: number | null
          tenant_id?: number | null
          updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "global_return_items_global_stock_id_fkey"
            columns: ["global_stock_id"]
            isOneToOne: false
            referencedRelation: "global_stocks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "global_return_items_parent_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "tenants"
            referencedColumns: ["id"]
          },
        ]
      }
      v_bill_events: {
        Row: {
          actor_id: string | null
          bill_id: number | null
          bill_kind: string | null
          bill_status_current: string | null
          created_at: string | null
          event_id: number | null
          event_type: string | null
          invoice_no: string | null
          payload: Json | null
          tenant_id: number | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_bill_lines_unified: {
        Row: {
          assigned_child_tenant_id: number | null
          barcode: string | null
          bill_currency_code: string | null
          bill_id: number | null
          bill_kind: string | null
          bill_meta: Json | null
          bill_status: string | null
          counterparty_profile_id: number | null
          counterparty_tenant_id: number | null
          description: string | null
          due_date: string | null
          global_stock_id: number | null
          invoice_date: string | null
          invoice_no: string | null
          item_kind: string | null
          line_created_at: string | null
          line_id: number | null
          line_meta: Json | null
          line_no: number | null
          line_source_entity: string | null
          line_source_id: string | null
          line_total: number | null
          product_id: number | null
          quantity: number | null
          shipment_id: number | null
          shipment_item_id: number | null
          source_entity: string | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          tenant_id: number | null
          unit_price: number | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_bills_unified: {
        Row: {
          bill_id: number | null
          counterparty_profile_id: number | null
          counterparty_tenant_id: number | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          has_due: boolean | null
          invoice_date: string | null
          invoice_no: string | null
          is_voided: boolean | null
          kind: string | null
          meta: Json | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          source_entity: string | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          status: string | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          updated_at: string | null
          written_off_amount: number | null
        }
        ComputedFields: never
        Insert: {
          bill_id?: number | null
          counterparty_profile_id?: number | null
          counterparty_tenant_id?: number | null
          created_at?: string | null
          created_by?: string | null
          currency_code?: string | null
          due_amount?: number | null
          due_date?: string | null
          from_profile_id?: number | null
          has_due?: never
          invoice_date?: string | null
          invoice_no?: string | null
          is_voided?: never
          kind?: string | null
          meta?: Json | null
          note?: string | null
          paid_amount?: number | null
          parent_bill_id?: number | null
          source_entity?: string | null
          source_id?: string | null
          source_key?: string | null
          source_type?: string | null
          status?: string | null
          tenant_id?: number | null
          to_profile_id?: number | null
          total_amount?: number | null
          updated_at?: string | null
          written_off_amount?: number | null
        }
        Update: {
          bill_id?: number | null
          counterparty_profile_id?: number | null
          counterparty_tenant_id?: number | null
          created_at?: string | null
          created_by?: string | null
          currency_code?: string | null
          due_amount?: number | null
          due_date?: string | null
          from_profile_id?: number | null
          has_due?: never
          invoice_date?: string | null
          invoice_no?: string | null
          is_voided?: never
          kind?: string | null
          meta?: Json | null
          note?: string | null
          paid_amount?: number | null
          parent_bill_id?: number | null
          source_entity?: string | null
          source_id?: string | null
          source_key?: string | null
          source_type?: string | null
          status?: string | null
          tenant_id?: number | null
          to_profile_id?: number | null
          total_amount?: number | null
          updated_at?: string | null
          written_off_amount?: number | null
        }
        Relationships: []
      }
      v_kernel_bill_summaries: {
        Row: {
          bill_id: number | null
          currency_code: string | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_date: string | null
          from_profile_id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          lifecycle_status: string | null
          open_books: number | null
          open_txn: number | null
          parent_bill_id: number | null
          payment_status: string | null
          profile_id: number | null
          settlement_status: string | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
        }
        ComputedFields: never
        Relationships: []
      }
      v_pot_balances: {
        Row: {
          amount: number | null
          cash_location_id: number | null
          cashbook_id: number | null
          created_at: string | null
          currency_code: string | null
          email: string | null
          entity_name: string | null
          is_default_lot: boolean | null
          phone: string | null
          point_code: string | null
          point_name: string | null
          pot_id: number | null
          pots_in_account: number | null
          profile_id: number | null
          profile_type: Database["public"]["Enums"]["profile_party_type"] | null
          tenant_id: number | null
          updated_at: string | null
        }
        ComputedFields: never
        Relationships: []
      }
    }
    Functions: {
      _assert_parent_warehouse_tenant: {
        Args: { p_tenant_id: number }
        Returns: undefined
      }
      _assert_shipment_ap_allocations_payable: {
        Args: { p_allocations: Json }
        Returns: undefined
      }
      _assert_shipment_ap_issue_allowed: {
        Args: { p_shipment_id: number }
        Returns: undefined
      }
      _assert_shipment_ap_payable: {
        Args: { p_shipment_id: number }
        Returns: undefined
      }
      _assert_shipment_cost_bucket_mutable: {
        Args: {
          p_bucket: Database["public"]["Enums"]["global_shipment_cost_bucket"]
          p_shipment_id: number
        }
        Returns: undefined
      }
      _assert_shipment_cost_entry_mutable: {
        Args: { p_entry_id: number }
        Returns: undefined
      }
      _attribute_bill_stock_line_to_order_item:
        | {
            Args: {
              p_global_stock_id: number
              p_line_meta: Json
              p_order_id: number
              p_product_id: number
            }
            Returns: number
          }
        | {
            Args: {
              p_global_stock_id: number
              p_line_meta: Json
              p_order_id: number
              p_product_id: number
              p_source_entity?: string
              p_source_id?: string
            }
            Returns: number
          }
      _bill_line_global_stock_id: {
        Args: {
          p_line: Omit<
            Database["public"]["Views"]["bill_lines"]["Row"],
            Database["public"]["Views"]["bill_lines"]["ComputedFields"]
          >
        }
        Returns: number
      }
      _build_dropship_courier_ap_paper: {
        Args: {
          p_cod: number
          p_courier: Omit<
            Database["public"]["Tables"]["courier_services"]["Row"],
            Database["public"]["Tables"]["courier_services"]["ComputedFields"]
          >
          p_delivery: number
          p_order: Omit<
            Database["public"]["Tables"]["shop_orders"]["Row"],
            Database["public"]["Tables"]["shop_orders"]["ComputedFields"]
          >
          p_total: number
        }
        Returns: Json
      }
      _build_shipment_ap_bucket_paper: {
        Args: {
          p_bucket: Database["public"]["Enums"]["global_shipment_cost_bucket"]
          p_ship: Omit<
            Database["public"]["Tables"]["global_shipments"]["Row"],
            Database["public"]["Tables"]["global_shipments"]["ComputedFields"]
          >
          p_shipment_id: number
        }
        Returns: Json
      }
      _can_view_parent_warehouse_stock: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      _can_view_stock_locations: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      _catalog_bill_qty_on_kernel_lines: {
        Args: {
          p_lines: Json
          p_order_item_id: number
          p_source_stock_id: number
        }
        Returns: number
      }
      _catalog_jsonb_qty_to_int: {
        Args: { p: Json; p_key?: string }
        Returns: number
      }
      _catalog_kernel_line_source_stock_id: {
        Args: { p_global_stock_id: number; p_meta: Json }
        Returns: number
      }
      _catalog_kernel_lines_drop_order_items: {
        Args: { p_lines: Json; p_order_item_ids: number[] }
        Returns: Json
      }
      _catalog_kernel_lines_from_bill: {
        Args: { p_bill_id: number; p_books_tenant_id: number }
        Returns: Json
      }
      _catalog_kernel_lines_remove_product_stock: {
        Args: {
          p_lines: Json
          p_order_item_id: number
          p_source_stock_id: number
        }
        Returns: Json
      }
      _catalog_merge_stock_kernel_line: {
        Args: {
          p_barcode?: string
          p_bill_stock_id: number
          p_description: string
          p_lines: Json
          p_order_item_id: number
          p_pick_id: number
          p_product_code?: string
          p_product_id: number
          p_quantity: number
          p_shipment_item_id: number
          p_source_stock_id: number
          p_unit_price: number
        }
        Returns: Json
      }
      _catalog_release_shop_order_stock_pick: {
        Args: { p_pick_id: number }
        Returns: undefined
      }
      _compose_legacy_items_to_kernel_lines: {
        Args: { p_items: Json }
        Returns: Json
      }
      _customer_group_still_due_bdt: {
        Args: { p_books_id: number; p_customer_group_id: number }
        Returns: number
      }
      _desk_bill_pay_cashbook_legs_json: {
        Args: {
          p_currency_code: string
          p_from_profile_id: number
          p_invoice_type: string
          p_tenant_id: number
          p_to_profile_id: number
        }
        Returns: Json
      }
      _desk_can_load_pay_cashbook: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      _desk_kernel_kind_invoice_type: {
        Args: { p_kind: string }
        Returns: string
      }
      _desk_kernel_net_balances_json: {
        Args: { p_bill_id: number }
        Returns: Json
      }
      _desk_kernel_payment_history_json: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      _desk_kernel_status_payment: {
        Args: { p_due: number; p_status: string }
        Returns: string
      }
      _desk_list_status_slug: {
        Args: {
          p_due_amount: number
          p_invoice_status: string
          p_kernel_status?: string
          p_payment_status: string
        }
        Returns: string
      }
      _desk_profile_cashbook_leg_json: {
        Args: {
          p_bill_profile_id: number
          p_books_tenant_id: number
          p_currency_code: string
        }
        Returns: Json
      }
      _desk_profile_json_public: {
        Args: { p_profile_id: number }
        Returns: Json
      }
      _document_number_format: {
        Args: {
          cfg: Omit<
            Database["public"]["Tables"]["document_number_configs"]["Row"],
            Database["public"]["Tables"]["document_number_configs"]["ComputedFields"]
          >
          p_period: string
          p_seq: number
          p_sub_type: string
        }
        Returns: string
      }
      _document_number_tenant_timezone: {
        Args: { p_fallback?: string; p_tenant_id: number }
        Returns: string
      }
      _get_bill_detail_bundle_from_kernel: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      _global_shipment_landed_fx_inputs: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      _insert_bill_line_from_compose_payload: {
        Args: { p_invoice_id: number; p_item_elem: Json; p_parent_id: number }
        Returns: number
      }
      _invoice_brand_staff_can_edit: {
        Args: { p_workspace_tenant_id: number }
        Returns: boolean
      }
      _kernel_advisory_shipment_money_lock: {
        Args: { p_shipment_id: number }
        Returns: undefined
      }
      _kernel_apply_custody_to_bill: {
        Args: { p_bill_id: number; p_books_amount: number; p_tenant_id: number }
        Returns: {
          allocated_books_amount: number
          allocated_txn_amount: number
          allocator_id: number
          allocator_kind: string
          bill_id: number
          books_rate_at_alloc: number | null
          created_at: string
          fx_realized_books_delta: number | null
          id: number
          pay_allocation_id: number | null
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "bill_settlements"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_apply_pay_leftover_to_bill: {
        Args: {
          p_allow_ap_payout?: boolean
          p_amount: number
          p_bill_id: number
          p_payment_id: number
          p_tenant_id: number
        }
        Returns: {
          amount: number
          bill_id: number | null
          commerce_invoice_id: number | null
          created_at: string
          global_invoice_id: number | null
          id: number
          invoice_id: number | null
          payment_id: number
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "pay_allocations"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_assert_purpose: {
        Args: {
          p_profile_id: number
          p_profile_type?: Database["public"]["Enums"]["profile_party_type"]
          p_purpose_code: string
        }
        Returns: {
          allowed_profile_types:
            | Database["public"]["Enums"]["profile_party_type"][]
            | null
          code: string
          custody_effect: string
          direction: string
          group_code: string
          is_active: boolean
          label: string
          legacy_source: string | null
          module_key: string
          party_rule: string
        }
        SetofOptions: {
          from: "*"
          to: "money_purposes"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_backfill_stock_bill_lines: {
        Args: { p_bill_id: number }
        Returns: undefined
      }
      _kernel_bill_document_kind_enum: {
        Args: { p_kind: string }
        Returns: Database["public"]["Enums"]["bill_document_kind"]
      }
      _kernel_bill_invoice_status_enum: {
        Args: { p_status: string }
        Returns: Database["public"]["Enums"]["global_invoice_status"]
      }
      _kernel_bill_invoice_type_enum: {
        Args: { p_kind: string }
        Returns: Database["public"]["Enums"]["global_invoice_type"]
      }
      _kernel_bill_open_components: {
        Args: { p_root_bill_id: number }
        Returns: {
          credit_open: number
          credits_issued: number
          debits_issued: number
          open_books: number
          open_txn: number
          settled_books: number
        }[]
      }
      _kernel_bounce_cheque_instrument_partial: {
        Args: { p_instrument_id: number; p_reason: string; p_tenant_id: number }
        Returns: Json
      }
      _kernel_bundle_for_ap_payout: {
        Args: {
          p_books_id: number
          p_cashbook_point_id: number
          p_cashbook_point_pot_id: number
          p_currency_code: string
          p_profile_id: number
        }
        Returns: number
      }
      _kernel_bundle_owner_profile_id: {
        Args: { p_bundle_id: number }
        Returns: number
      }
      _kernel_cash_bundle_detail_json: {
        Args: { p_bundle_id: number }
        Returns: Json
      }
      _kernel_cashbook_axes_for_profile: {
        Args: { p_profile_id: number }
        Returns: {
          account_class: Database["public"]["Enums"]["cashbook_account_class"]
          books_tenant_id: number
          entity_id: number
          entity_type: string
        }[]
      }
      _kernel_cashbook_money_profile_id: {
        Args: { p_books_id: number; p_entity_id: number; p_entity_type: string }
        Returns: number
      }
      _kernel_claim_pay_idempotency: {
        Args: { p_key: string; p_tenant_id: number }
        Returns: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "pays"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_dropship_return_credit_note: {
        Args: {
          p_lines?: Json
          p_parent_bill_id: number
          p_reason: string
          p_return_charge: number
          p_return_credit: number
        }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_finalize_pay_idempotency: {
        Args: { p_key: string; p_pay_id: number; p_tenant_id: number }
        Returns: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "pays"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_freeze_bill_txn_face: {
        Args: { p_bill_id: number }
        Returns: undefined
      }
      _kernel_invoice_type_to_bill_kind: {
        Args: { p_type: Database["public"]["Enums"]["global_invoice_type"] }
        Returns: string
      }
      _kernel_lock_bills: { Args: { p_bill_ids: number[] }; Returns: undefined }
      _kernel_map_money_profile_id_to_public: {
        Args: { p_books_tenant_id: number; p_money_profile_id: number }
        Returns: number
      }
      _kernel_open_lot_rows_for_list: {
        Args: {
          p_books_id: number
          p_currency_code?: string
          p_profile_id: number
        }
        Returns: {
          amount: number
          currency_code: string
        }[]
      }
      _kernel_open_lot_sum: {
        Args: {
          p_books_id: number
          p_currency_code: string
          p_profile_id: number
        }
        Returns: number
      }
      _kernel_patch_bill_header: {
        Args: {
          p_bill_id: number
          p_counterparty_profile_id?: number
          p_meta_patch?: Json
          p_note?: string
        }
        Returns: undefined
      }
      _kernel_pay_direction_party: {
        Args: { p_entity_type: string; p_source: string }
        Returns: string
      }
      _kernel_pay_direction_tenant: {
        Args: { p_source: string }
        Returns: string
      }
      _kernel_pay_row_json: {
        Args: {
          p_counterparty_name?: string
          p_direction: string
          p_perspective?: string
          py: Omit<
            Database["public"]["Tables"]["pays"]["Row"],
            Database["public"]["Tables"]["pays"]["ComputedFields"]
          >
        }
        Returns: Json
      }
      _kernel_point_location_balance: {
        Args: {
          p_books_tenant_id: number
          p_currency_code: string
          p_location_code: string
          p_profile_id: number
        }
        Returns: number
      }
      _kernel_post_commission_payout: {
        Args: {
          p_amount: number
          p_cashbook_point_id?: number
          p_cashbook_point_pot_id?: number
          p_idempotency_key?: string
          p_note?: string
          p_paid_on: string
          p_payout_method?: string
          p_profile_id: number
          p_reference?: string
          p_source_id?: string
          p_tenant_id: number
        }
        Returns: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "pays"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_post_owner_withdraw: {
        Args: {
          p_amount: number
          p_cashbook_point_id: number
          p_idempotency_key?: string
          p_note?: string
          p_paid_on: string
          p_reference?: string
          p_tenant_id: number
        }
        Returns: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "pays"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_post_tenant_deposit: {
        Args: {
          p_amount: number
          p_cashbook_point_id: number
          p_idempotency_key?: string
          p_note?: string
          p_received_on: string
          p_reference?: string
          p_tenant_id: number
        }
        Returns: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "pays"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_profile_pay_row_json: {
        Args: {
          p_viewed_profile_id: number
          py: Omit<
            Database["public"]["Tables"]["pays"]["Row"],
            Database["public"]["Tables"]["pays"]["ComputedFields"]
          >
        }
        Returns: Json
      }
      _kernel_purpose_from_source: {
        Args: { p_source: string }
        Returns: string
      }
      _kernel_record_pay_bill_settlement: {
        Args: {
          p_bill_id: number
          p_books_amount: number
          p_payment_id: number
          p_tenant_id: number
          p_update_unallocated?: boolean
        }
        Returns: {
          amount: number
          bill_id: number | null
          commerce_invoice_id: number | null
          created_at: string
          global_invoice_id: number | null
          id: number
          invoice_id: number | null
          payment_id: number
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "pay_allocations"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_resolve_bill_id_from_alloc: {
        Args: {
          p_bill_id: number
          p_global_invoice_id: number
          p_invoice_id: number
        }
        Returns: number
      }
      _kernel_resolve_cash_location_id: {
        Args: { p_books_tenant_id: number; p_profile_id: number; p_ref: number }
        Returns: number
      }
      _kernel_resolve_pay_profile_endpoints: {
        Args: {
          p_books_id: number
          p_counterparty_profile_id: number
          p_description?: string
          p_from_profile_id?: number
          p_note?: string
          p_source: string
          p_to_profile_id?: number
        }
        Returns: {
          description: string
          from_profile_id: number
          legacy_profile_id: number
          to_profile_id: number
        }[]
      }
      _kernel_reverse_payment: {
        Args: { p_payment_id: number; p_reason: string; p_tenant_id: number }
        Returns: Json
      }
      _kernel_settlement_amounts_from_pay_alloc: {
        Args: {
          p_alloc_books: number
          p_bill: Omit<
            Database["public"]["Views"]["bills"]["Row"],
            Database["public"]["Views"]["bills"]["ComputedFields"]
          >
          p_pay: Omit<
            Database["public"]["Tables"]["pays"]["Row"],
            Database["public"]["Tables"]["pays"]["ComputedFields"]
          >
        }
        Returns: {
          allocated_books_amount: number
          allocated_txn_amount: number
          books_rate_at_alloc: number
          fx_realized_books_delta: number
        }[]
      }
      _kernel_tenant_mirror_profile_id: {
        Args: { p_books_tenant_id: number }
        Returns: number
      }
      _kernel_unwind_pay_settlements_up_to: {
        Args: { p_books_cap: number; p_payment_id: number }
        Returns: number
      }
      _kernel_update_compose_draft: {
        Args: { p_bill_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      _kernel_update_compose_draft_json: {
        Args: { p_invoice_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      _kernel_upsert_compose_draft: {
        Args: { p_payload: Json }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _kernel_upsert_compose_draft_json: {
        Args: { p_payload: Json }
        Returns: Json
      }
      _kernel_upsert_dropship_courier_ap: {
        Args: { p_keep_as_draft?: boolean; p_order_id: number }
        Returns: Json
      }
      _kernel_upsert_dropship_courier_ar: {
        Args: { p_keep_as_draft?: boolean; p_order_id: number }
        Returns: Json
      }
      _kernel_upsert_shop_order_draft: {
        Args: { p_payload: Json }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _list_shipment_cost_ap_bills_json: {
        Args: {
          p_books_tenant_id: number
          p_include_voided?: boolean
          p_shipment_id: number
        }
        Returns: Json
      }
      _mark_customer_report_stale_by_profiles: {
        Args: { p_profile_ids: number[] }
        Returns: undefined
      }
      _newest_pickable_stock_for_network_search: {
        Args: {
          p_context_tenant_id: number
          p_product_id?: number
          p_search?: string
          p_search_field?: string
        }
        Returns: {
          available_atp: number
          global_stock_id: number
          location_name: string
          shipment_name: string
        }[]
      }
      _pp_ap_bills_extras_summary: {
        Args: {
          p_customer_group_id: number
          p_exclude_ar_bill_id?: number
          p_line_ids: number[]
          p_tenant_id: number
        }
        Returns: Json
      }
      _pp_ap_store_extra_lines_json: {
        Args: {
          p_other_fee: number
          p_shipping_fee: number
          p_store_host: string
          p_tax_fee: number
        }
        Returns: Json
      }
      _pp_ar_store_extra_lines_json: {
        Args: {
          p_ap_fee_allocations?: Json
          p_apply_profit_on_fees: boolean
          p_books_exchange_rate: number
          p_other_fee: number
          p_profit_pct: number
          p_shipping_fee: number
          p_tax_fee: number
          p_txn_ccy: string
        }
        Returns: Json
      }
      _pp_assert_customer_request_access: {
        Args: { p_request_id: number; p_tenant_id: number }
        Returns: {
          member_id: number
          people_group_id: number
          request_status: string
        }[]
      }
      _pp_auto_upsert_draft_ap_bill_for_order: {
        Args: {
          p_origin_order_number: string
          p_supplier_group_id: number
          p_tenant_id: number
        }
        Returns: number
      }
      _pp_auto_upsert_draft_ap_bill_for_order_host: {
        Args: {
          p_origin_order_number: string
          p_store_host: string
          p_supplier_group_id: number
          p_tenant_id: number
        }
        Returns: number
      }
      _pp_batch_uk_good_sum: {
        Args: { p_batch_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_bill_active_fx_rate: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_bill_line_order_line_id: {
        Args: {
          p_meta: Json
          p_source_entity: string
          p_source_id: string
          p_tenant_id: number
        }
        Returns: number
      }
      _pp_bundle_billed_items_agg: {
        Args: { p_bundle_id: number; p_tenant_id: number }
        Returns: {
          billed_qty: number
          order_line_id: number
        }[]
      }
      _pp_derive_placement_from_quantities: {
        Args: {
          p_cart_qty: number
          p_current_placement: string
          p_current_status: string
          p_delivered_qty: number
          p_in_flight_qty: number
          p_local_damaged_qty: number
          p_local_lost_qty: number
          p_local_warehouse_qty: number
          p_needed_qty: number
          p_placed_qty: number
          p_received_qty: number
          p_uk_lost_qty: number
          p_uk_refund_qty: number
        }
        Returns: string
      }
      _pp_ensure_default_parcel_for_batch: {
        Args: { p_batch_id: number; p_tenant_id: number }
        Returns: undefined
      }
      _pp_find_order_parcel_by_tracking: {
        Args: {
          p_origin_order_number: string
          p_supplier_group_id: number
          p_tenant_id: number
          p_tracking_number: string
        }
        Returns: number
      }
      _pp_mark_report_snapshot_stale: {
        Args: { p_tenant_id: number }
        Returns: undefined
      }
      _pp_normalize_bucket_instructions: {
        Args: { p_payload: Json }
        Returns: Json
      }
      _pp_normalize_tracking_urls: {
        Args: { p_tracking_url?: string; p_tracking_urls?: string[] }
        Returns: string[]
      }
      _pp_order_line_active_cargo_shipped_qty: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_allocatable_qty: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_ap_billable_qty: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_ap_billable_qty_for_update: {
        Args: { p_bill_id: number; p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_ap_qty_on_bill: {
        Args: { p_bill_id: number; p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_ar_billable_qty: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_ar_billable_qty_for_update: {
        Args: { p_bill_id: number; p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_ar_qty_on_bill: {
        Args: { p_bill_id: number; p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_batch_lost_sum: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_batch_refund_sum: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_billed_qty: {
        Args: { p_kind: string; p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_linked_bills_json: {
        Args: { p_kind: string; p_line_id: number; p_tenant_id: number }
        Returns: Json
      }
      _pp_order_line_local_received_sum: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_local_warehouse_qty: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_matches_stage: {
        Args: {
          l: Omit<
            Database["public"]["Tables"]["pp_order_lines"]["Row"],
            Database["public"]["Tables"]["pp_order_lines"]["ComputedFields"]
          >
          p_stage: string
          p_tenant_id: number
        }
        Returns: boolean
      }
      _pp_order_line_primary_shipment_meta: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: {
          shipment_id: number
          shipment_status: string
        }[]
      }
      _pp_order_line_purchase_batches_json: {
        Args: { p_order_line_id: number; p_tenant_id: number }
        Returns: Json
      }
      _pp_order_line_shipments_json: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: Json
      }
      _pp_order_line_shipped_qty: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_to_json: {
        Args: {
          l: Omit<
            Database["public"]["Tables"]["pp_order_lines"]["Row"],
            Database["public"]["Tables"]["pp_order_lines"]["ComputedFields"]
          >
          p_shipment_id?: number
          p_shipment_status?: string
        }
        Returns: Json
      }
      _pp_order_line_uk_good_qty: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_uk_good_sum: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_uk_ready_qty: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_order_line_url_host: { Args: { p_url: string }; Returns: string }
      _pp_order_lines_by_ids_json: {
        Args: { p_line_ids: number[]; p_tenant_id: number }
        Returns: Json
      }
      _pp_purchase_batch_uk_ready_qty: {
        Args: { p_purchase_batch_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_resolve_proxy_customer_member: {
        Args: { p_tenant_id: number }
        Returns: {
          member_id: number
          people_group_id: number
        }[]
      }
      _pp_resolve_proxy_supplier_member: {
        Args: { p_people_group_member_id?: number; p_tenant_id: number }
        Returns: {
          member_id: number
          people_group_id: number
        }[]
      }
      _pp_shipment_line_ar_billed_qty: {
        Args: { p_shipment_line_id: number; p_tenant_id: number }
        Returns: number
      }
      _pp_shipment_to_json: {
        Args: {
          s: Omit<
            Database["public"]["Tables"]["pp_shipment"]["Row"],
            Database["public"]["Tables"]["pp_shipment"]["ComputedFields"]
          >
        }
        Returns: Json
      }
      _pp_sync_order_line_from_batches: {
        Args: { p_order_line_id: number; p_tenant_id: number }
        Returns: undefined
      }
      _pp_sync_order_line_tracking_ids: {
        Args: {
          p_order_line_id: number
          p_tenant_id: number
          p_tracking_urls: string[]
        }
        Returns: undefined
      }
      _pp_sync_tracking_from_parcels: {
        Args: {
          p_batch_id?: number
          p_order_line_id: number
          p_tenant_id: number
        }
        Returns: undefined
      }
      _pp_sync_web_price_to_line_and_draft_ap_bill: {
        Args: {
          p_batch_id: number
          p_order_line_id: number
          p_tenant_id: number
          p_web_purchase_price: number
        }
        Returns: undefined
      }
      _pp_touch_store: {
        Args: {
          p_customer_group_id: number
          p_tenant_id: number
          p_url: string
        }
        Returns: undefined
      }
      _pp_upsert_purchase_batch: {
        Args: {
          p_currency_code: string
          p_order_line_id: number
          p_origin_order_number: string
          p_payment_ref: string
          p_placed_qty: number
          p_supplier_group_id: number
          p_tenant_id: number
          p_web_purchase_price?: number
        }
        Returns: number
      }
      _recompute_shop_order_item_fulfillment: {
        Args: { p_order_item_id: number }
        Returns: undefined
      }
      _refresh_pp_shipment_snapshot_core: {
        Args: {
          p_only_if_stale?: boolean
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: {
          actual_weight_kg: number
          ap_cargo_bdt: number
          ap_extras_bdt: number
          ap_items_bdt: number
          ar_cargo_bdt: number
          ar_extras_bdt: number
          ar_items_bdt: number
          billed_units: number
          billed_weight_kg: number
          bills_json: NonNullable<Json>
          boxed_weight_kg: number
          cargo_partner_name: string | null
          collected_bdt: number
          is_stale: boolean
          lines_json: NonNullable<Json>
          local_received_units: number
          loss_damage_cost_bdt: number
          loss_units: number
          margin_pct: number
          net_profit_bdt: number
          refreshed_at: string | null
          refreshed_by: string | null
          settlement_fx_rate: number
          shipment_code: string
          shipment_id: number
          shipment_name: string
          source_currency: string
          status: string
          tenant_id: number
          total_cost_bdt: number
          total_revenue_bdt: number
          total_units: number
          unbilled_potential_bdt: number
          unbilled_units: number
        }
        SetofOptions: {
          from: "*"
          to: "pp_report_shipment_snapshot"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _resolve_document_number_config: {
        Args: { p_doc_type: string; p_tenant_id: number }
        Returns: {
          date_format: string | null
          doc_type: string
          id: number
          is_active: boolean
          padding: number
          period: string
          prefix: string
          separator: string
          sub_type_literal: string | null
          sub_type_mode: string
          tenant_id: number | null
          timezone: string
        }
        SetofOptions: {
          from: "*"
          to: "document_number_configs"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _resolve_shipment_cost_ap_kernel_parties: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      _resolve_shop_cart_stock_pins: {
        Args: {
          p_global_stock_allocation_id: number
          p_global_stock_id: number
        }
        Returns: Record<string, unknown>
      }
      _rpc_problem_meta: {
        Args: { p_code: string }
        Returns: Record<string, unknown>
      }
      _set_global_stocks_archived_for_shipment: {
        Args: { p_archive: boolean; p_shipment_id: number }
        Returns: undefined
      }
      _shipment_ap_bill_require_section_meta: {
        Args: { p_meta: Json; p_shipment_id: number }
        Returns: Json
      }
      _shipment_ap_bucket_is_valid: {
        Args: { p_bucket: string }
        Returns: boolean
      }
      _shipment_bill_belongs_to_shipment: {
        Args: { p_bill_id: number; p_shipment_id: number }
        Returns: boolean
      }
      _shipment_buckets_append: {
        Args: {
          p_bill_id: number
          p_bucket: string
          p_currency_code: string
          p_shipment_id: number
        }
        Returns: Json
      }
      _shipment_buckets_remove: {
        Args: { p_bill_id: number; p_shipment_id: number }
        Returns: Json
      }
      _shipment_cost_ap_ensure_public_from_profile: {
        Args: { p_books_tenant_id: number }
        Returns: number
      }
      _shipment_cost_ap_ensure_public_to_profile: {
        Args: {
          p_books_tenant_id: number
          p_bucket: Database["public"]["Enums"]["global_shipment_cost_bucket"]
          p_ship: Omit<
            Database["public"]["Tables"]["global_shipments"]["Row"],
            Database["public"]["Tables"]["global_shipments"]["ComputedFields"]
          >
        }
        Returns: Record<string, unknown>
      }
      _shipment_cost_bucket_has_issued_ap: {
        Args: {
          p_bucket: Database["public"]["Enums"]["global_shipment_cost_bucket"]
          p_shipment_id: number
        }
        Returns: boolean
      }
      _shipment_kernel_capitalizable_bucket_total: {
        Args: { p_bucket: string; p_shipment_id: number }
        Returns: number
      }
      _shipment_money_advisory_lock: {
        Args: { p_shipment_id: number }
        Returns: undefined
      }
      _shipment_money_lock_shipment_ids: {
        Args: { p_shipment_ids: number[] }
        Returns: undefined
      }
      _shipment_money_workspace_tenant: {
        Args: { p_shipment_id: number }
        Returns: number
      }
      _shop_order_allows_stock_pick: {
        Args: {
          p_order: Omit<
            Database["public"]["Tables"]["shop_orders"]["Row"],
            Database["public"]["Tables"]["shop_orders"]["ComputedFields"]
          >
        }
        Returns: boolean
      }
      _shop_order_item_billed_qty: {
        Args: { p_order_item_id: number }
        Returns: number
      }
      _shop_order_item_target_qty: {
        Args: { p_item_id: number }
        Returns: number
      }
      _staff_assert_customer_group_member_manage: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: {
          accent_color: string | null
          created_at: string
          deleted_at: string | null
          id: number
          is_active: boolean
          name: string
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "customer_groups"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _stamp_global_shipment_outcome_costs: {
        Args: { p_shipment_id: number }
        Returns: number
      }
      _stock_location_is_leaf: { Args: { p_id: number }; Returns: boolean }
      _stock_spine_finalize_inbound_movement: {
        Args: { p_movement_id: number }
        Returns: undefined
      }
      _stock_spine_receive_shipment_outcomes: {
        Args: { p_shipment_id: number; p_stock_rows?: Json }
        Returns: Json
      }
      _stock_spine_upsert_receive_lot: {
        Args: {
          p_availability: Database["public"]["Enums"]["stock_availability"]
          p_delta: number
          p_grade_tag_id: number
          p_location_id: number
          p_outcome_id: number
          p_shipment_item_id: number
          p_stock_type_id: number
          p_tenant_id: number
        }
        Returns: number
      }
      _sync_dropship_courier_ap_bill_details: {
        Args: {
          p_allow_line_sync?: boolean
          p_bill_id: number
          p_order_id: number
        }
        Returns: undefined
      }
      _sync_dropship_courier_ar_bill_details: {
        Args: {
          p_allow_line_sync?: boolean
          p_bill_id: number
          p_order_id: number
        }
        Returns: undefined
      }
      _undo_wallet_ledger_row_before_delete: {
        Args: {
          p_row: Omit<
            Database["public"]["Tables"]["cashbook_entries"]["Row"],
            Database["public"]["Tables"]["cashbook_entries"]["ComputedFields"]
          >
        }
        Returns: undefined
      }
      _upsert_shipment_ap_bill:
        | {
            Args: {
              p_amount: number
              p_ap_kind: string
              p_issued_by_tenant_id: number
              p_profile_id: number
              p_shipment_id: number
              p_shipment_name: string
              p_tenant_id: number
            }
            Returns: number
          }
        | {
            Args: {
              p_amount: number
              p_ap_kind: string
              p_ap_paper?: Json
              p_issued_by_tenant_id: number
              p_keep_as_draft?: boolean
              p_profile_id: number
              p_shipment_id: number
              p_shipment_name: string
              p_source_key?: string
              p_tenant_id: number
            }
            Returns: number
          }
      _validate_stock_location_nesting: {
        Args: {
          p_kind: Database["public"]["Enums"]["stock_location_kind"]
          p_parent_location_id: number
          p_tenant_id: number
        }
        Returns: undefined
      }
      _write_security_audit_log: {
        Args: {
          p_action: string
          p_after_state?: Json
          p_before_state?: Json
          p_event_category: string
          p_reason?: string
          p_target_id: string
          p_target_table: string
          p_tenant_id: number
        }
        Returns: undefined
      }
      add_child_line_to_parent_shipment: {
        Args: {
          p_parent_shipment_id: number
          p_source_id: number
          p_source_type: string
        }
        Returns: {
          add_method: Database["public"]["Enums"]["global_shipment_item_add_method"]
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          landed_cost_bdt: number | null
          name: string
          ordered_quantity: number
          package_weight: number
          product_code: string | null
          product_id: number | null
          product_weight: number
          purchase_price: number
          received_quantity: number | null
          section_id: number | null
          shipment_id: number
          sort_order: number
          source_child_tenant_id: number | null
          source_id: number | null
          source_type: string | null
          updated_at: string
          vendor_id: number | null
        }
        SetofOptions: {
          from: "*"
          to: "global_shipment_items"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      add_comment: {
        Args: {
          p_body: string
          p_entity_id: string
          p_entity_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      add_demand_bucket_item_internal: {
        Args: {
          p_product_id: number
          p_profile_id: number
          p_quantity?: number
          p_snapshot?: Json
          p_source_id?: number
          p_source_type: Database["public"]["Enums"]["demand_bucket_source_type"]
          p_tenant_id: number
        }
        Returns: {
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          name: string
          note: string | null
          popped_at: string | null
          popped_into_id: number | null
          popped_into_type: string | null
          product_code: string | null
          product_id: number
          profile_id: number
          quantity: number
          source_id: number | null
          source_type: Database["public"]["Enums"]["demand_bucket_source_type"]
          status: Database["public"]["Enums"]["demand_bucket_status"]
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "customer_demand_bucket_items"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      add_dropship_order_gift_item: {
        Args: {
          p_gift_added_by?: string
          p_gift_cost_amount?: number
          p_gift_cost_charged_to?: string
          p_gift_source: string
          p_order_id: number
          p_product_id: number
          p_quantity: number
          p_shop_customer_stock_id?: number
        }
        Returns: Json
      }
      add_global_return_item:
        | {
            Args: {
              p_invoice_id: number
              p_invoice_item_id: number
              p_note?: string
              p_quantity: number
              p_return_charge_amount?: number
            }
            Returns: {
              created_at: string
              global_stock_id: number | null
              id: number
              invoice_id: number
              invoice_item_id: number
              note: string | null
              quantity: number
              return_charge_amount: number
              tenant_id: number
              updated_at: string
            }
            SetofOptions: {
              from: "*"
              to: "sales_return_items"
              isOneToOne: true
              isSetofReturn: false
            }
          }
        | {
            Args: {
              p_invoice_id: number
              p_invoice_item_id: number
              p_note?: string
              p_quantity: number
              p_return_accounting_amount: number
              p_return_charge_amount?: number
              p_return_face_amount: number
              p_to_availability?: Database["public"]["Enums"]["stock_availability"]
              p_to_grade_tag_id?: number
            }
            Returns: {
              created_at: string
              global_stock_id: number | null
              id: number
              invoice_id: number
              invoice_item_id: number
              note: string | null
              quantity: number
              return_charge_amount: number
              tenant_id: number
              updated_at: string
            }
            SetofOptions: {
              from: "*"
              to: "sales_return_items"
              isOneToOne: true
              isSetofReturn: false
            }
          }
      add_global_shipment_item: {
        Args: { p_item: Json; p_shipment_id: number }
        Returns: Json
      }
      add_pbc_backlog_to_costing_file: {
        Args: { p_backlog_ids: number[]; p_file_id: number }
        Returns: number[]
      }
      add_pbc_backlog_to_file: {
        Args: { p_backlog_ids: number[]; p_file_id: number }
        Returns: number[]
      }
      add_pp_order_line: {
        Args: {
          p_description?: string
          p_needed_qty: number
          p_request_id: number
          p_tenant_id: number
          p_url: string
        }
        Returns: Json
      }
      add_pp_order_line_staff: {
        Args: {
          p_description?: string
          p_image_url?: string
          p_is_added_to_cart?: boolean
          p_needed_qty: number
          p_origin_order_number?: string
          p_placed_qty?: number
          p_placement_status?: string
          p_pp_supplier_group_id?: number
          p_product_name?: string
          p_request_id: number
          p_tenant_id: number
          p_tracking_url?: string
          p_tracking_urls?: string[]
          p_unit_price?: number
          p_url: string
        }
        Returns: Json
      }
      add_pp_shipment_lines: {
        Args: {
          p_allocations: Json
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      add_shipment_item_from_product: {
        Args: {
          p_product_id: number
          p_quantity: number
          p_shipment_id: number
        }
        Returns: {
          barcode: string | null
          cost_bdt: number | null
          created_at: string
          id: number
          image_url: string | null
          inspected: boolean
          marker_tag: string | null
          method: string
          name: string | null
          order_id: number | null
          package_weight: number | null
          price_gbp: number | null
          product_code: string | null
          product_id: number | null
          product_weight: number | null
          quantity: number
          receiving_splits: Json | null
          shipment_id: number
          sort_order: number
          source_child_tenant_id: number | null
          source_id: number | null
          source_type: string | null
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "shipment_items"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      add_shipment_item_manual:
        | {
            Args: {
              p_barcode?: string
              p_damaged_quantity?: number
              p_image_url?: string
              p_name?: string
              p_package_weight?: number
              p_price_gbp?: number
              p_product_code?: string
              p_product_id?: number
              p_product_weight?: number
              p_quantity?: number
              p_received_quantity?: number
              p_shipment_id: number
              p_stolen_quantity?: number
            }
            Returns: {
              barcode: string | null
              cost_bdt: number | null
              created_at: string
              id: number
              image_url: string | null
              inspected: boolean
              marker_tag: string | null
              method: string
              name: string | null
              order_id: number | null
              package_weight: number | null
              price_gbp: number | null
              product_code: string | null
              product_id: number | null
              product_weight: number | null
              quantity: number
              receiving_splits: Json | null
              shipment_id: number
              sort_order: number
              source_child_tenant_id: number | null
              source_id: number | null
              source_type: string | null
              updated_at: string
            }
            SetofOptions: {
              from: "*"
              to: "shipment_items"
              isOneToOne: true
              isSetofReturn: false
            }
          }
        | {
            Args: {
              p_barcode?: string
              p_cost_bdt?: number
              p_image_url?: string
              p_name?: string
              p_package_weight?: number
              p_price_gbp?: number
              p_product_code?: string
              p_product_id?: number
              p_product_weight?: number
              p_quantity?: number
              p_receiving_splits?: Json
              p_shipment_id: number
            }
            Returns: {
              barcode: string | null
              cost_bdt: number | null
              created_at: string
              id: number
              image_url: string | null
              inspected: boolean
              marker_tag: string | null
              method: string
              name: string | null
              order_id: number | null
              package_weight: number | null
              price_gbp: number | null
              product_code: string | null
              product_id: number | null
              product_weight: number | null
              quantity: number
              receiving_splits: Json | null
              shipment_id: number
              sort_order: number
              source_child_tenant_id: number | null
              source_id: number | null
              source_type: string | null
              updated_at: string
            }
            SetofOptions: {
              from: "*"
              to: "shipment_items"
              isOneToOne: true
              isSetofReturn: false
            }
          }
      add_shop_order_item_stock_pick:
        | {
            Args: {
              p_global_stock_id: number
              p_order_item_id: number
              p_quantity: number
            }
            Returns: Json
          }
        | {
            Args: {
              p_global_stock_id: number
              p_limit?: number
              p_offset?: number
              p_order_item_id: number
              p_quantity: number
              p_search?: string
            }
            Returns: Json
          }
      add_stock_movement_line: {
        Args: {
          p_from_availability?: Database["public"]["Enums"]["stock_availability"]
          p_from_grade_tag_id?: number
          p_from_location_id?: number
          p_movement_id: number
          p_quantity: number
          p_stock_id: number
          p_to_availability?: Database["public"]["Enums"]["stock_availability"]
          p_to_grade_tag_id?: number
          p_to_location_id?: number
        }
        Returns: Json
      }
      add_to_shop_cart: {
        Args: {
          p_customer_sell_price_amount?: number
          p_customer_sell_price_currency_id?: number
          p_global_stock_allocation_id?: number
          p_global_stock_id?: number
          p_grade_slug?: string
          p_listing_id?: number
          p_product_id: number
          p_quantity?: number
          p_shop_id: number
        }
        Returns: Json
      }
      adjust_inventory_reserved_for_product: {
        Args: { p_delta: number; p_product_id: number; p_tenant_id: number }
        Returns: undefined
      }
      advance_dropship_order_status: {
        Args: {
          p_bank_trx_id?: string
          p_order_id: number
          p_remittance_ref?: string
          p_target_status: Database["public"]["Enums"]["shop_order_status"]
        }
        Returns: Json
      }
      allocate_payment_to_global_invoice: {
        Args: {
          p_amount: number
          p_global_invoice_id: number
          p_payment_id: number
          p_tenant_id: number
        }
        Returns: {
          amount: number
          bill_id: number | null
          commerce_invoice_id: number | null
          created_at: string
          global_invoice_id: number | null
          id: number
          invoice_id: number | null
          payment_id: number
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "pay_allocations"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      ap_bill_channel_currency: {
        Args: { p_channel_meta: Json }
        Returns: string
      }
      ap_bill_channel_foreign_face: {
        Args: { p_channel_meta: Json }
        Returns: number
      }
      apply_dropship_fulfillment_draft: {
        Args: { p_lines: Json; p_order_id: number }
        Returns: undefined
      }
      apply_dropship_issued_bill_notes_at_deliver: {
        Args: { p_order_id: number }
        Returns: Json
      }
      apply_dropship_order_charge_lines: {
        Args: { p_charge_lines: Json; p_order_id: number }
        Returns: undefined
      }
      apply_dropship_payout_settlement_fifo: {
        Args: { p_amount: number; p_profile_id: number; p_tenant_id: number }
        Returns: undefined
      }
      apply_dropship_reseller_unit_purchase: {
        Args: { p_order_id: number; p_unit_sell_price_amount: number }
        Returns: undefined
      }
      apply_global_invoice_target_total: {
        Args: {
          p_dry_run?: boolean
          p_invoice_id: number
          p_target_total: number
        }
        Returns: Json
      }
      apply_global_shipment_purchase_balance: {
        Args: {
          p_adjustments: Json
          p_shipment_id: number
          p_transaction_rate?: number
        }
        Returns: Json
      }
      apply_global_shipment_weight_balance: {
        Args: {
          p_adjustments: Json
          p_shipment_id: number
          p_transaction_rate?: number
        }
        Returns: Json
      }
      apply_pp_cargo_claim_deduction: {
        Args: {
          p_cargo_bill_id?: number
          p_claim_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      apply_settlement_to_bill: {
        Args: {
          p_allocator_id: number
          p_allocator_kind: string
          p_bill_id: number
          p_books_amount: number
          p_tenant_id: number
        }
        Returns: {
          allocated_books_amount: number
          allocated_txn_amount: number
          allocator_id: number
          allocator_kind: string
          bill_id: number
          books_rate_at_alloc: number | null
          created_at: string
          fx_realized_books_delta: number | null
          id: number
          pay_allocation_id: number | null
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "bill_settlements"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      apply_shipment_outcome_vendor_discount: {
        Args: {
          p_new_purchase_price: number
          p_quantity: number
          p_shipment_id: number
          p_source_outcome_id: number
        }
        Returns: Json
      }
      apply_shop_auto_gift_items: {
        Args: { p_order_id: number }
        Returns: Json
      }
      approve_stock_physical_count: {
        Args: { p_count_id: number }
        Returns: Json
      }
      archive_shipment: {
        Args: { p_id: number }
        Returns: {
          archived_at: string | null
          assigned_child_tenant_id: number | null
          buckets: NonNullable<Json>
          cargo_company_id: number | null
          cargo_invoice_total: number | null
          closed_at: string | null
          costs_locked: boolean
          costs_locked_at: string | null
          costs_locked_by: string | null
          created_at: string
          flight_boarded_date: string | null
          id: number
          inventory_added: boolean
          is_archived: boolean
          is_closed: boolean
          name: string
          progress_flow_id: number | null
          progress_tag_id: number | null
          public_tracking_token: string | null
          purchase_invoice_total: number | null
          received_date: string | null
          received_weight: number | null
          shipment_cost_currency_id: number | null
          shipment_purchase_currency_id: number | null
          status: string
          stock_ready: boolean
          tenant_id: number
          tenant_shipment_id: number | null
          total_weight_kg: number | null
          type: Database["public"]["Enums"]["global_shipment_type"]
          updated_at: string
          vendor_id: number | null
        }
        SetofOptions: {
          from: "*"
          to: "global_shipments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      archive_shipment_progress_flow: {
        Args: { p_archive?: boolean; p_flow_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          name: string
          slug: string
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "shipment_progress_flows"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      archive_shipment_progress_flow_stage: {
        Args: { p_archive?: boolean; p_flow_stage_id: number }
        Returns: {
          color: string
          flow_id: number
          flow_stage_id: number
          is_active: boolean
          name: string
          slug: string
          sort_order: number
          tag_id: number
        }[]
      }
      archive_shipment_progress_tag: {
        Args: { p_archive?: boolean; p_tag_id: number }
        Returns: {
          category_id: number | null
          color: string
          created_at: string
          created_by_email: string
          group_name: string | null
          id: number
          is_active: boolean
          is_system: boolean
          metadata: NonNullable<Json>
          name: string
          slug: string
          sort_order: number | null
          tenant_id: number | null
          type: string
        }
        SetofOptions: {
          from: "*"
          to: "tags"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      assert_comment_entity_allowed: {
        Args: {
          p_entity_id: string
          p_entity_type: string
          p_tenant_id: number
        }
        Returns: undefined
      }
      assert_kernel_money_access: {
        Args: { p_action?: string; p_profile_id?: number; p_tenant_id: number }
        Returns: undefined
      }
      assert_shop_customer_group_within_credit_limit: {
        Args: { p_customer_group_id: number; p_shop_id: number }
        Returns: undefined
      }
      assert_staff_can_place_catalog_order_on_behalf: {
        Args: { p_customer_group_id: number; p_shop_id: number }
        Returns: undefined
      }
      assert_staff_can_place_dropship_order_on_behalf: {
        Args: { p_customer_group_id: number; p_shop_id: number }
        Returns: undefined
      }
      assign_customer_group_member_role: {
        Args: { p_cgm_id: number; p_tenant_role_id: number }
        Returns: {
          added_by: number | null
          created_at: string
          customer_group_id: number
          email: string
          id: number
          is_active: boolean
          name: string
          role: Database["public"]["Enums"]["customer_group_role"]
          tenant_role_id: number | null
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "customer_group_members"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      assign_membership_role: {
        Args: { p_membership_id: number; p_tenant_role_id: number }
        Returns: {
          accent_color: string | null
          created_at: string
          email: string
          id: number
          investor_id: number | null
          is_active: boolean
          name: string | null
          preference: NonNullable<Json>
          role: Database["public"]["Enums"]["app_role"]
          tenant_id: number | null
          tenant_role_id: number | null
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "memberships"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      assign_shipment_to_child: {
        Args: {
          p_child_tenant_id: number
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      auth_investor_id: { Args: Record<PropertyKey, never>; Returns: number }
      auth_tenant_id: { Args: Record<PropertyKey, never>; Returns: number }
      backfill_document_number_counters_from_sales_invoice_counters: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      backfill_document_number_counters_from_tenant_shipments: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      bounce_cheque_instrument: {
        Args: { p_instrument_id: number; p_reason: string; p_tenant_id: number }
        Returns: Json
      }
      browse_dropship_listings_for_staff_order: {
        Args: {
          p_customer_group_id: number
          p_limit?: number
          p_search?: string
          p_shop_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      browse_shop_catalog_for_admin: {
        Args: {
          p_cursor_id?: number
          p_cursor_name?: string
          p_include_below_min_units?: boolean
          p_limit?: number
          p_search?: string
          p_shop_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      browse_shop_catalog_for_customer: {
        Args: {
          p_brand?: string
          p_category?: string
          p_cursor_id?: number
          p_cursor_name?: string
          p_limit?: number
          p_search?: string
          p_shop_slug: string
          p_tenant_id: number
        }
        Returns: Json
      }
      build_catalog_shop_order_wholesale_draft_payload: {
        Args: {
          p_order_id: number
          p_settlement_kind?: Database["public"]["Enums"]["bill_settlement_kind"]
        }
        Returns: Json
      }
      build_default_dropship_settlement_charge_lines: {
        Args: {
          p_order: Omit<
            Database["public"]["Tables"]["shop_orders"]["Row"],
            Database["public"]["Tables"]["shop_orders"]["ComputedFields"]
          >
        }
        Returns: Json
      }
      build_dropship_management_charge_lines: {
        Args: {
          p_order: Omit<
            Database["public"]["Tables"]["shop_orders"]["Row"],
            Database["public"]["Tables"]["shop_orders"]["ComputedFields"]
          >
          p_settlement_id?: number
        }
        Returns: Json
      }
      build_dropship_tenant_b2b_invoice_payload: {
        Args: {
          p_invoice_id?: number
          p_invoice_no?: string
          p_note?: string
          p_order_id: number
          p_profile_id?: number
        }
        Returns: Json
      }
      build_preorder_demand_invoice_items: {
        Args: { p_document_id: number; p_document_type: string }
        Returns: Json
      }
      bulk_add_global_shipment_items: {
        Args: { p_items: Json; p_shipment_id: number }
        Returns: {
          add_method: Database["public"]["Enums"]["global_shipment_item_add_method"]
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          landed_cost_bdt: number | null
          name: string
          ordered_quantity: number
          package_weight: number
          product_code: string | null
          product_id: number | null
          product_weight: number
          purchase_price: number
          received_quantity: number | null
          section_id: number | null
          shipment_id: number
          sort_order: number
          source_child_tenant_id: number | null
          source_id: number | null
          source_type: string | null
          updated_at: string
          vendor_id: number | null
        }[]
        SetofOptions: {
          from: "*"
          to: "global_shipment_items"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      bulk_add_shipment_items_from_product_ids: {
        Args: { p_items: Json; p_shipment_id: number }
        Returns: {
          barcode: string | null
          cost_bdt: number | null
          created_at: string
          id: number
          image_url: string | null
          inspected: boolean
          marker_tag: string | null
          method: string
          name: string | null
          order_id: number | null
          package_weight: number | null
          price_gbp: number | null
          product_code: string | null
          product_id: number | null
          product_weight: number | null
          quantity: number
          receiving_splits: Json | null
          shipment_id: number
          sort_order: number
          source_child_tenant_id: number | null
          source_id: number | null
          source_type: string | null
          updated_at: string
        }[]
        SetofOptions: {
          from: "*"
          to: "shipment_items"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      bulk_allocate_shipment_stock:
        | {
            Args: {
              p_allocations?: Json
              p_child_tenant_id: number
              p_shipment_id: number
            }
            Returns: Json
          }
        | {
            Args: {
              p_child_tenant_id: number
              p_shipment_id: number
              p_tenant_id: number
            }
            Returns: number
          }
      bulk_apply_shop_markup:
        | {
            Args: {
              p_listing_ids?: number[]
              p_markup_amount?: number
              p_markup_type?: string
              p_shop_id: number
              p_target_price?: string
            }
            Returns: number
          }
        | {
            Args: {
              p_listing_ids?: number[]
              p_markup_percentage?: number
              p_shop_id: number
            }
            Returns: number
          }
      bulk_clear_catalog_draft_bill_picks: {
        Args: {
          p_bill_id: number
          p_order_item_ids: number[]
          p_tenant_id: number
        }
        Returns: Json
      }
      bulk_delete_global_shipment_items: {
        Args: { p_item_ids: number[]; p_shipment_id: number }
        Returns: number
      }
      bulk_delete_shipment_items_by_product_id: {
        Args: { p_items: Json; p_shipment_id: number }
        Returns: number
      }
      bulk_fifo_pick_catalog_draft_bill: {
        Args: {
          p_bill_id: number
          p_order_item_ids: number[]
          p_tenant_id: number
        }
        Returns: Json
      }
      bulk_place_pp_order_lines_supplier: {
        Args: {
          p_line_ids: number[]
          p_origin_order_number: string
          p_payment_ref: string
          p_people_group_member_id: number
          p_placed_qty?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      bulk_update_catalog_order_items_for_staff: {
        Args: { p_order_id: number; p_tenant_id: number; p_updates: Json }
        Returns: Json
      }
      bulk_update_global_shipment_items: {
        Args: { p_shipment_id: number; p_updates: Json }
        Returns: {
          add_method: Database["public"]["Enums"]["global_shipment_item_add_method"]
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          landed_cost_bdt: number | null
          name: string
          ordered_quantity: number
          package_weight: number
          product_code: string | null
          product_id: number | null
          product_weight: number
          purchase_price: number
          received_quantity: number | null
          section_id: number | null
          shipment_id: number
          sort_order: number
          source_child_tenant_id: number | null
          source_id: number | null
          source_type: string | null
          updated_at: string
          vendor_id: number | null
        }[]
        SetofOptions: {
          from: "*"
          to: "global_shipment_items"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      bulk_update_pp_order_lines_staff: {
        Args: { p_line_ids: number[]; p_patch: Json; p_tenant_id: number }
        Returns: Json
      }
      bulk_update_thrift_stock_locations: {
        Args: {
          p_box_id?: number
          p_shelf_id?: number
          p_stock_ids: number[]
          p_tenant_id: number
        }
        Returns: undefined
      }
      bulk_update_thrift_stock_statuses: {
        Args: { p_status: string; p_stock_ids: number[]; p_tenant_id: number }
        Returns: undefined
      }
      bulk_upsert_preorder_demand_vendor_placements: {
        Args: { p_lines: Json; p_tenant_id: number }
        Returns: Json
      }
      bump_tenant_permission_version: {
        Args: { p_tenant_id: number }
        Returns: undefined
      }
      calculate_costing_auxiliary_price_gbp: {
        Args: { p_delivery_price_gbp: number; p_price_in_web_gbp: number }
        Returns: number
      }
      calculate_costing_item_type_surcharge_gbp: {
        Args: { p_item_type: string }
        Returns: number
      }
      calculate_landed_unit_cost: {
        Args: { p_shipment_item_id: number }
        Returns: number
      }
      can_access_preorder_demand_tenant: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_act_on_parent_tenant_stock: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_act_on_stock_movement_context: {
        Args: {
          p_reference_id?: string
          p_reference_type?: string
          p_tenant_id: number
        }
        Returns: boolean
      }
      can_admin_manage_costing_file: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_administer_customer_group: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_assign_membership_role: {
        Args: {
          p_target_role: Database["public"]["Enums"]["app_role"]
          p_target_tenant_id: number
        }
        Returns: boolean
      }
      can_customer_access_costing_file: {
        Args: { p_customer_group_id: number }
        Returns: boolean
      }
      can_customer_access_shop: {
        Args: { p_shop_id: number }
        Returns: boolean
      }
      can_customer_access_store: {
        Args: { p_store_id: number }
        Returns: boolean
      }
      can_customer_negotiate_on_shop: {
        Args: { p_shop_id: number }
        Returns: boolean
      }
      can_customer_see_shop_price: {
        Args: { p_shop_id: number }
        Returns: boolean
      }
      can_customer_see_store_price: {
        Args: { p_store_id: number }
        Returns: boolean
      }
      can_manage_costing: { Args: { p_tenant_id: number }; Returns: boolean }
      can_manage_costing_file_viewers: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_manage_costing_item: { Args: { p_file_id: number }; Returns: boolean }
      can_manage_customer_group: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_manage_customer_group_member: {
        Args: { p_customer_group_id: number }
        Returns: boolean
      }
      can_manage_membership: {
        Args: {
          p_target_role: Database["public"]["Enums"]["app_role"]
          p_target_tenant_id: number
        }
        Returns: boolean
      }
      can_manage_products: { Args: { p_tenant_id: number }; Returns: boolean }
      can_manage_products_for_books_tenant: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_manage_products_for_parent: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_manage_shipment: { Args: { p_tenant_id: number }; Returns: boolean }
      can_manage_shipment_by_id: {
        Args: { p_shipment_id: number }
        Returns: boolean
      }
      can_staff_access_costing_file: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_tenant_view_costing_file_viewer: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_update_membership_row: {
        Args: {
          p_existing_role: Database["public"]["Enums"]["app_role"]
          p_existing_tenant_id: number
        }
        Returns: boolean
      }
      can_view_costing_file: {
        Args: { p_costing_file_id: number }
        Returns: boolean
      }
      can_view_costing_file_items: {
        Args: { p_costing_file_id: number }
        Returns: boolean
      }
      can_view_costing_internal: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_view_costing_item: { Args: { p_file_id: number }; Returns: boolean }
      can_view_products_customer: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_view_products_for_books_tenant: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_view_products_for_parent: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_view_products_internal: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_view_tenant_modules: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      can_write_app_tenant_tasks: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      cancel_demand_bucket_item: {
        Args: { p_bucket_item_id: number }
        Returns: {
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          name: string
          note: string | null
          popped_at: string | null
          popped_into_id: number | null
          popped_into_type: string | null
          product_code: string | null
          product_id: number
          profile_id: number
          quantity: number
          source_id: number | null
          source_type: Database["public"]["Enums"]["demand_bucket_source_type"]
          status: Database["public"]["Enums"]["demand_bucket_status"]
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "customer_demand_bucket_items"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      cancel_pp_order_line_unplaced_qty: {
        Args: {
          p_cancel_qty: number
          p_order_line_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      cancel_pp_shipment: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: Json
      }
      cancel_shop_order: {
        Args: {
          p_keep_draft_bills?: boolean
          p_order_id: number
          p_reason?: string
        }
        Returns: Json
      }
      cancel_shop_order_dropship: {
        Args: { p_order_id: number; p_reason?: string }
        Returns: Json
      }
      canonicalize_dropship_order_wallet_source_ids: {
        Args: { p_order_id: number }
        Returns: undefined
      }
      cashbook_books_tenant_id: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      cashbook_staff_can_edit: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      cashbook_staff_can_view: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      ceil_thrift_retail_price: { Args: { p_price: number }; Returns: number }
      check_login_membership: {
        Args: { p_email: string; p_scope: string }
        Returns: {
          has_match: boolean
          matched_role: Database["public"]["Enums"]["app_role"]
          member_created_at: string
          member_email: string
          member_id: number
          member_is_active: boolean
          member_tenant_id: number
          member_updated_at: string
        }[]
      }
      check_proxy_login_access: {
        Args: { p_email: string; p_tenant_id?: number }
        Returns: {
          has_match: boolean
          matched_role: string
          member_created_at: string
          member_email: string
          member_id: number
          member_is_active: boolean
          member_name: string
          member_tenant_id: number
          member_updated_at: string
          people_group_id: number
          people_group_is_active: boolean
          people_group_name: string
          people_group_type: string
        }[]
      }
      check_shipment_bill_references: {
        Args: { p_shipment_id: number }
        Returns: string[]
      }
      check_shop_login_access: {
        Args: {
          p_email: string
          p_shop_type?: Database["public"]["Enums"]["shop_type_enum"]
          p_tenant_id?: number
        }
        Returns: {
          customer_group_id: number
          customer_group_is_active: boolean
          customer_group_name: string
          has_match: boolean
          matched_role: Database["public"]["Enums"]["customer_group_role"]
          member_created_at: string
          member_email: string
          member_id: number
          member_is_active: boolean
          member_name: string
          member_tenant_id: number
          member_updated_at: string
        }[]
      }
      check_store_access: { Args: { p_store_id: number }; Returns: boolean }
      clear_shop_cart_item_resell_discount_request: {
        Args: { p_cart_item_id: number }
        Returns: Json
      }
      clear_shop_order_item_unavailable: {
        Args: { p_order_item_id: number }
        Returns: Json
      }
      close_global_shipment: { Args: { p_shipment_id: number }; Returns: Json }
      close_preorder_demand_document: {
        Args: {
          p_close_action: string
          p_document_id: number
          p_document_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      commit_dropship_ready_for_pickup_bundle: {
        Args: {
          p_desk?: Json
          p_fulfillment?: Json
          p_order_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      commit_sales_bill_stock: { Args: { p_bill_id: number }; Returns: number }
      commit_wholesale_bill_stock: {
        Args: { p_bill_id: number }
        Returns: number
      }
      compute_dropship_order_reseller_purchase: {
        Args: { p_order_id: number }
        Returns: {
          order_item_quantity: number
          reseller_purchase_cost: number
          reseller_unit_purchase_cost: number
        }[]
      }
      compute_dropship_settlement_totals:
        | {
            Args: {
              p_charge_lines: Json
              p_collected_cod: number
              p_discount_company_pay: number
              p_reseller_purchase_cost: number
            }
            Returns: {
              company_profit: number
              merchant_paid_charges: number
              reseller_profit: number
              total_cost: number
            }[]
          }
        | {
            Args: {
              p_charge_lines: Json
              p_company_procurement_cost: number
              p_discount_company_pay: number
              p_items_resell_total: number
              p_order_discount_amount: number
              p_reseller_purchase_cost: number
            }
            Returns: {
              company_profit: number
              merchant_paid_charges: number
              reseller_profit: number
              total_cost: number
            }[]
          }
      compute_product_shipment_package_weight_prefill: {
        Args: {
          p_buffer_pct?: number
          p_limit?: number
          p_product_id: number
          p_tenant_id: number
        }
        Returns: number
      }
      compute_thrift_landed_unit_cost: {
        Args: { p_stock_id: number }
        Returns: number
      }
      confirm_courier_remittance_to_tenant: {
        Args: {
          p_bank_trx_id?: string
          p_courier_charge?: number
          p_order_id: number
          p_remittance_ref?: string
        }
        Returns: Json
      }
      confirm_dropship_recipient_call:
        | { Args: { p_order_id: number }; Returns: Json }
        | { Args: { p_order_id: number; p_tenant_id?: number }; Returns: Json }
      confirm_shop_order: { Args: { p_order_id: number }; Returns: undefined }
      convert_wholesale_draft_to_retail: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      count_costing_files_for_actor: {
        Args: { p_customer_group_id?: number; p_tenant_id?: number }
        Returns: number
      }
      count_search_stock_network: {
        Args: {
          p_context_tenant_id: number
          p_exclude_zero_qty?: boolean
          p_mode?: string
          p_product_id?: number
          p_search?: string
          p_search_field?: string
          p_shipment_id?: number
          p_status?: string
        }
        Returns: number
      }
      create_and_post_stock_movement: {
        Args: {
          p_movement_type?: Database["public"]["Enums"]["stock_movement_type"]
          p_notes?: string
          p_quantity: number
          p_reference_id?: string
          p_reference_type?: string
          p_stock_id: number
          p_tenant_id: number
          p_to_availability?: Database["public"]["Enums"]["stock_availability"]
          p_to_grade_tag_id?: number
          p_to_location_id?: number
        }
        Returns: Json
      }
      create_bill_adjustment: {
        Args: {
          p_amount: number
          p_cashbook_point_id?: number
          p_issue?: boolean
          p_kind: string
          p_lines?: Json
          p_parent_bill_id: number
          p_reason: string
          p_refund_amount?: number
        }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_cargo_company_with_wallet: {
        Args: {
          p_address?: string
          p_code: string
          p_email?: string
          p_name: string
          p_notes?: string
          p_phone?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      create_catalog_shop_order_wholesale_draft_bill: {
        Args: {
          p_order_id: number
          p_settlement_kind?: Database["public"]["Enums"]["bill_settlement_kind"]
          p_tenant_id: number
        }
        Returns: Json
      }
      create_costing_file:
        | {
            Args: {
              p_customer_group_id: number
              p_market: string
              p_name: string
              p_status?: Database["public"]["Enums"]["costing_file_status"]
              p_tenant_id?: number
            }
            Returns: {
              created_at: string
              created_by_email: string
              customer_group_id: number
              default_shipment_id: number
              id: number
              market: string
              name: string
              status: Database["public"]["Enums"]["costing_file_status"]
              tenant_id: number
              updated_at: string
            }[]
          }
        | {
            Args: {
              p_customer_group_id: number
              p_market: string
              p_name: string
              p_tenant_id: number
            }
            Returns: {
              created_at: string
              created_by_email: string
              customer_group_id: number
              id: number
              market: string
              name: string
              status: Database["public"]["Enums"]["costing_file_status"]
              tenant_id: number
              updated_at: string
            }[]
          }
      create_costing_file_item_request:
        | {
            Args: {
              p_costing_file_id: number
              p_quantity: number
              p_website_url: string
            }
            Returns: {
              costing_file_id: number
              created_at: string
              created_by_email: string
              id: number
              quantity: number
              status: Database["public"]["Enums"]["costing_file_item_status"]
              updated_at: string
              website_url: string
            }[]
          }
        | {
            Args: {
              p_costing_file_id: number
              p_item_type?: string
              p_quantity: number
              p_website_url: string
            }
            Returns: {
              costing_file_id: number
              created_at: string
              created_by_email: string
              id: number
              item_type: string
              quantity: number
              status: Database["public"]["Enums"]["costing_file_item_status"]
              updated_at: string
              website_url: string
            }[]
          }
      create_customer_account: {
        Args: {
          p_accent_color?: string
          p_address?: string
          p_admin_email?: string
          p_admin_name?: string
          p_group_name: string
          p_phone?: string
          p_phone_country_code?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      create_customer_group_member_for_staff: {
        Args: {
          p_customer_group_id: number
          p_email: string
          p_is_active?: boolean
          p_name: string
          p_role: Database["public"]["Enums"]["customer_group_role"]
          p_tenant_id: number
          p_tenant_role_id?: number
        }
        Returns: Json
      }
      create_invoice_from_preorder_demand_document: {
        Args: {
          p_document_id: number
          p_document_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      create_or_update_courier_remittance_batch: {
        Args: {
          p_bank_trx_id?: string
          p_batch_id?: number
          p_batch_no?: string
          p_courier_charges_amount?: number
          p_courier_service_id?: string
          p_gross_cod_amount?: number
          p_items?: Json
          p_net_deposited_amount?: number
          p_note?: string
          p_payment_date?: string
          p_tenant_id?: number
        }
        Returns: Json
      }
      create_pp_ap_bill_from_lines: {
        Args: {
          p_currency_code: string
          p_line_ids: number[]
          p_note?: string
          p_other_fee?: number
          p_quantities?: Json
          p_request_nonce?: string
          p_shipping_fee?: number
          p_tax_fee?: number
          p_tenant_id: number
          p_web_purchase_prices?: Json
        }
        Returns: Json
      }
      create_pp_ap_vendor_credit_note: {
        Args: {
          p_amount?: number
          p_complaint_id: number
          p_notes?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      create_pp_ar_bill_from_lines: {
        Args: {
          p_ap_fee_allocations?: Json
          p_apply_profit_on_fees?: boolean
          p_books_exchange_rate: number
          p_line_ids: number[]
          p_note?: string
          p_other_fee?: number
          p_profit_pct: number
          p_quantities?: Json
          p_request_nonce?: string
          p_shipping_fee?: number
          p_tax_fee?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      create_pp_ar_cargo_bill: {
        Args: {
          p_books_exchange_rate: number
          p_bundle_id?: number
          p_cargo_rate_per_kg: number
          p_customer_group_id: number
          p_invoice_date?: string
          p_note?: string
          p_shipment_id?: number
          p_tenant_id: number
          p_txn_currency_code: string
          p_weight_kg: number
        }
        Returns: Json
      }
      create_pp_ar_credit_note: {
        Args: {
          p_amount?: number
          p_apply_to_parent?: boolean
          p_line_quantities?: Json
          p_note?: string
          p_parent_bill_id: number
          p_request_nonce?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      create_pp_bundle_box: {
        Args: { p_bundle_id: number; p_tenant_id: number }
        Returns: Json
      }
      create_pp_cargo_bill_from_shipment: {
        Args: {
          p_amount: number
          p_cargo_invoice_no?: string
          p_currency_code: string
          p_invoice_date?: string
          p_note?: string
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      create_pp_cargo_claim: {
        Args: {
          p_claim_amount: number
          p_claim_type: string
          p_currency_code?: string
          p_notes?: string
          p_qty: number
          p_shipment_line_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      create_pp_people_group: {
        Args: {
          p_name: string
          p_profit_rate?: number
          p_tenant_id: number
          p_type: string
        }
        Returns: Json
      }
      create_pp_people_group_member: {
        Args: {
          p_email: string
          p_name: string
          p_people_group_id: number
          p_role: string
          p_tenant_id: number
        }
        Returns: Json
      }
      create_pp_purchase_request_draft: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      create_pp_purchase_request_staff: {
        Args: {
          p_bucket_instructions?: Json
          p_customer_group_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      create_pp_shipment: {
        Args: {
          p_name: string
          p_pp_cargo_group_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      create_product_based_costing_file_for_tenant: {
        Args: { p_payload: Json }
        Returns: {
          buy_currency_code: string
          buy_currency_id: number
          cargo_rate_kg_gbp: number | null
          conversion_rate: number | null
          created_at: string
          customer_group_id: number | null
          default_shipment_id: number | null
          id: number
          invoice_id: number | null
          market_code: string | null
          name: string | null
          note: string | null
          offer_pricing_mode: Database["public"]["Enums"]["pbc_offer_pricing_mode"]
          profile_id: number | null
          profit_rate: number | null
          sell_currency_code: string
          sell_currency_id: number
          status: string | null
          tenant_id: number | null
          updated_at: string
          vat_rate: number | null
          vendor_charges_distributed_at: string | null
          vendor_charges_distributed_qty: number | null
          vendor_charges_distributed_total: number | null
          vendor_code: string | null
          vendor_id: number | null
          vendor_other_charge: number
          vendor_shipping_charge: number
          vendor_tax_charge: number
        }
        SetofOptions: {
          from: "*"
          to: "product_based_costing_files"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_sales_invoice: {
        Args: {
          p_due_date?: string
          p_invoice_date?: string
          p_invoice_no?: string
          p_invoice_type?: Database["public"]["Enums"]["global_invoice_type"]
          p_note?: string
          p_profile_id?: number
          p_recipient_address?: string
          p_recipient_name?: string
          p_recipient_phone?: string
          p_recipient_profile_id?: number
          p_retail_billing_mode?: Database["public"]["Enums"]["retail_billing_mode"]
          p_tenant_id: number
        }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_sales_invoice_from_payload: {
        Args: { p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      create_shipment: {
        Args: { p_name: string; p_shipment_type?: string; p_tenant_id: number }
        Returns: {
          cargo_conversion_rate: number | null
          cargo_rate: number | null
          created_at: string
          id: number
          inventory_added: boolean
          market_code: string | null
          name: string
          product_conversion_rate: number | null
          received_weight: number | null
          shipment_type: string
          status: string
          tenant_id: number
          tenant_shipment_id: number
          transaction_rate: number | null
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "shipments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_shipment_ap_bill_v2: {
        Args: { p_bucket: string; p_payload: Json; p_shipment_id: number }
        Returns: Json
      }
      create_shipment_draft: {
        Args: {
          p_cargo_company_id?: number
          p_name: string
          p_tenant_id: number
          p_type: Database["public"]["Enums"]["global_shipment_type"]
          p_vendor_id?: number
        }
        Returns: {
          archived_at: string | null
          assigned_child_tenant_id: number | null
          buckets: NonNullable<Json>
          cargo_company_id: number | null
          cargo_invoice_total: number | null
          closed_at: string | null
          costs_locked: boolean
          costs_locked_at: string | null
          costs_locked_by: string | null
          created_at: string
          flight_boarded_date: string | null
          id: number
          inventory_added: boolean
          is_archived: boolean
          is_closed: boolean
          name: string
          progress_flow_id: number | null
          progress_tag_id: number | null
          public_tracking_token: string | null
          purchase_invoice_total: number | null
          received_date: string | null
          received_weight: number | null
          shipment_cost_currency_id: number | null
          shipment_purchase_currency_id: number | null
          status: string
          stock_ready: boolean
          tenant_id: number
          tenant_shipment_id: number | null
          total_weight_kg: number | null
          type: Database["public"]["Enums"]["global_shipment_type"]
          updated_at: string
          vendor_id: number | null
        }
        SetofOptions: {
          from: "*"
          to: "global_shipments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_shipment_progress_flow: {
        Args: { p_name: string; p_tenant_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          name: string
          slug: string
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "shipment_progress_flows"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_shipment_progress_flow_stage: {
        Args: {
          p_color?: string
          p_flow_id: number
          p_name: string
          p_sort_order?: number
        }
        Returns: {
          color: string
          flow_id: number
          flow_stage_id: number
          is_active: boolean
          name: string
          slug: string
          sort_order: number
          tag_id: number
        }[]
      }
      create_shipment_progress_tag: {
        Args: {
          p_color?: string
          p_name: string
          p_sort_order?: number
          p_tenant_id: number
        }
        Returns: {
          category_id: number | null
          color: string
          created_at: string
          created_by_email: string
          group_name: string | null
          id: number
          is_active: boolean
          is_system: boolean
          metadata: NonNullable<Json>
          name: string
          slug: string
          sort_order: number | null
          tenant_id: number | null
          type: string
        }
        SetofOptions: {
          from: "*"
          to: "tags"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_stock_movement: {
        Args: {
          p_movement_type: Database["public"]["Enums"]["stock_movement_type"]
          p_notes?: string
          p_reference_id?: string
          p_reference_type?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      create_stock_physical_count: {
        Args: { p_location_id?: number; p_notes?: string; p_tenant_id: number }
        Returns: Json
      }
      create_task: {
        Args: {
          p_assigned_user_ids?: string[]
          p_description?: string
          p_due_date?: string
          p_entry_type?: string
          p_priority?: string
          p_project_slug?: string
          p_status?: string
          p_tenant_id: number
          p_title?: string
        }
        Returns: Json
      }
      create_task_project: {
        Args: { p_name: string; p_slug: string; p_tenant_id: number }
        Returns: Json
      }
      create_tenant_for_superadmin: {
        Args: {
          p_is_active?: boolean
          p_name: string
          p_parent_id?: number
          p_public_domain?: string
          p_slug: string
        }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number
          preference: Json
          public_domain: string
          slug: string
          updated_at: string
        }[]
      }
      create_tenant_module_for_superadmin: {
        Args: {
          p_is_active?: boolean
          p_module_key: string
          p_tenant_id: number
        }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          module_key: string
          tenant_id: number
          updated_at: string
        }[]
      }
      create_tenant_role: {
        Args: {
          p_is_admin?: boolean
          p_name: string
          p_scope: string
          p_slug: string
          p_tenant_id: number
        }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          is_admin: boolean
          is_system: boolean
          name: string
          scope: string
          slug: string
          source_app_role: Database["public"]["Enums"]["app_role"] | null
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "tenant_roles"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_thrift_sales_invoice: {
        Args: {
          p_advance_amount?: number
          p_advance_note?: string
          p_cod_fee_amount?: number
          p_cod_fee_paid_by?: string
          p_courier_amount?: number
          p_courier_paid_by?: string
          p_courier_provider?: string
          p_courier_provider_id?: number
          p_created_by?: string
          p_customer_address?: string
          p_customer_address_parts?: Json
          p_customer_name?: string
          p_customer_notes?: string
          p_customer_phone?: string
          p_customer_secondary_phone?: string
          p_date?: string
          p_invoice_number?: string
          p_items?: Json
          p_meta?: Json
          p_notes?: string
          p_packing_amount?: number
          p_packing_paid_by?: string
          p_payment_method?: string
          p_payment_status?: string
          p_sale_channel?: string
          p_tenant_id: number
          p_total_invoice_amount?: number
        }
        Returns: Json
      }
      create_thrift_sales_return: {
        Args: {
          p_created_by?: string
          p_invoice_id: number
          p_items: Json
          p_notes?: string
          p_return_courier_amount?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      create_vendor_with_wallet:
        | {
            Args: {
              p_address?: string
              p_code: string
              p_email?: string
              p_market_code: string
              p_name: string
              p_phone?: string
              p_tenant_id: number
              p_website?: string
            }
            Returns: Json
          }
        | {
            Args: {
              p_address?: string
              p_code: string
              p_currency_code?: string
              p_email?: string
              p_market_code: string
              p_name: string
              p_phone?: string
              p_tenant_id: number
              p_website?: string
            }
            Returns: Json
          }
      credit_dropship_profit_from_courier_remittance: {
        Args: {
          p_amount: number
          p_invoice_allocated: number
          p_net_remitted: number
          p_order_id: number
          p_payment_id: number
          p_profile_id: number
          p_reference: string
          p_tenant_id: number
        }
        Returns: undefined
      }
      current_authenticated_email: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      current_costing_item_actor_role: {
        Args: { p_costing_file_id: number }
        Returns: string
      }
      current_customer_group_id: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      current_selected_customer_group_id: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      current_tenant_id: { Args: Record<PropertyKey, never>; Returns: number }
      current_user_email: { Args: Record<PropertyKey, never>; Returns: string }
      custom_access_token_hook: { Args: { event: Json }; Returns: Json }
      customer_accessible_catalog_glance: {
        Args: {
          p_customer_group_id: number
          p_shop_type?: Database["public"]["Enums"]["shop_type_enum"]
          p_tenant_id: number
        }
        Returns: Json
      }
      customer_can_select_shop: {
        Args: { p_shop_id: number; p_tenant_id: number }
        Returns: boolean
      }
      customer_confirm_shop_order: {
        Args: { p_order_id: number }
        Returns: undefined
      }
      customer_counter_offer: {
        Args: { p_items: Json; p_order_id: number }
        Returns: undefined
      }
      customer_shop_order_glance_bucket: {
        Args: { p_status: Database["public"]["Enums"]["shop_order_status"] }
        Returns: string
      }
      customer_shop_order_glance_segment: {
        Args: { p_status: Database["public"]["Enums"]["shop_order_status"] }
        Returns: string
      }
      default_phone_country_code_for_market: {
        Args: { p_market_code: string }
        Returns: string
      }
      default_pickable_stock_location_id: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      default_putaway_stock_location_id: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      default_returns_stock_location_id: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      default_sellable_global_stock_type_id: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      default_stock_grade_tag_id: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      delete_bill_brand_term_for_staff: {
        Args: { p_tenant_id: number; p_term_id: number }
        Returns: Json
      }
      delete_catalog_shop_order_draft_bill: {
        Args: { p_bill_id: number }
        Returns: Json
      }
      delete_customer_group: { Args: { p_id: number }; Returns: undefined }
      delete_customer_group_member_for_staff: {
        Args: {
          p_customer_group_id: number
          p_member_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      delete_customer_group_member_grant: {
        Args: { p_action: string; p_cgm_id: number; p_module_key: string }
        Returns: undefined
      }
      delete_draft_bill_from_desk: {
        Args: { p_bill_id: number }
        Returns: undefined
      }
      delete_global_shipment_cost_entry: {
        Args: { p_id: number }
        Returns: undefined
      }
      delete_global_stock_allocation: {
        Args: { p_allocation_id: number }
        Returns: undefined
      }
      delete_invoice_brand_for_staff: {
        Args: { p_brand_id: number; p_tenant_id: number }
        Returns: Json
      }
      delete_membership_grant: {
        Args: {
          p_action: string
          p_membership_id: number
          p_module_key: string
        }
        Returns: undefined
      }
      delete_my_push_subscription: {
        Args: { p_fcm_token: string }
        Returns: Json
      }
      delete_pp_ap_bill_draft: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: undefined
      }
      delete_pp_batch_parcel: {
        Args: {
          p_parcel_id: number
          p_people_group_member_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      delete_pp_cargo_bill_draft: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: undefined
      }
      delete_pp_order_line: {
        Args: { p_line_id: number; p_request_id: number; p_tenant_id: number }
        Returns: Json
      }
      delete_pp_order_line_purchase_batch: {
        Args: {
          p_batch_id: number
          p_people_group_member_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      delete_pp_order_line_staff: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: Json
      }
      delete_pp_purchase_request_draft: {
        Args: { p_request_id: number; p_tenant_id: number }
        Returns: Json
      }
      delete_pp_shipment: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: undefined
      }
      delete_product_based_costing_file_for_tenant: {
        Args: { p_file_id: number }
        Returns: {
          buy_currency_code: string
          buy_currency_id: number
          cargo_rate_kg_gbp: number | null
          conversion_rate: number | null
          created_at: string
          customer_group_id: number | null
          default_shipment_id: number | null
          id: number
          invoice_id: number | null
          market_code: string | null
          name: string | null
          note: string | null
          offer_pricing_mode: Database["public"]["Enums"]["pbc_offer_pricing_mode"]
          profile_id: number | null
          profit_rate: number | null
          sell_currency_code: string
          sell_currency_id: number
          status: string | null
          tenant_id: number | null
          updated_at: string
          vat_rate: number | null
          vendor_charges_distributed_at: string | null
          vendor_charges_distributed_qty: number | null
          vendor_charges_distributed_total: number | null
          vendor_code: string | null
          vendor_id: number | null
          vendor_other_charge: number
          vendor_shipping_charge: number
          vendor_tax_charge: number
        }
        SetofOptions: {
          from: "*"
          to: "product_based_costing_files"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      delete_shipment: { Args: { p_id: number }; Returns: undefined }
      delete_shipment_item_quantity: {
        Args: { p_id: number; p_quantity: number }
        Returns: boolean
      }
      delete_shipment_order: { Args: { p_id: number }; Returns: undefined }
      delete_shipment_outcome_vendor_credit: {
        Args: { p_credit_id: number }
        Returns: undefined
      }
      delete_shop: {
        Args: { p_shop_id: number; p_tenant_id: number }
        Returns: undefined
      }
      delete_shop_auto_gift_item: { Args: { p_id: number }; Returns: Json }
      delete_shop_order: { Args: { p_order_id: number }; Returns: undefined }
      delete_shop_order_item: {
        Args: { p_order_item_id: number }
        Returns: undefined
      }
      delete_shop_order_items_for_staff: {
        Args: { p_order_id: number; p_order_item_ids: number[] }
        Returns: undefined
      }
      delete_shop_orders_for_staff: {
        Args: { p_order_ids: number[]; p_tenant_id: number }
        Returns: Json
      }
      delete_shop_product_listing: {
        Args: { p_listing_id: number; p_tenant_id: number }
        Returns: boolean
      }
      delete_stock_location: { Args: { p_id: number }; Returns: undefined }
      delete_store: { Args: { p_id: number }; Returns: undefined }
      delete_task_project: {
        Args: { p_project_id: number; p_tenant_id: number }
        Returns: Json
      }
      delete_tenant_for_superadmin: {
        Args: { p_tenant_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number
          preference: Json
          public_domain: string
          slug: string
          updated_at: string
        }[]
      }
      delete_tenant_module_for_superadmin: {
        Args: { p_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          module_key: string
          tenant_id: number
          updated_at: string
        }[]
      }
      delete_tenant_role: { Args: { p_role_id: number }; Returns: undefined }
      delete_thrift_stocks: {
        Args: { p_stock_ids: number[]; p_tenant_id: number }
        Returns: Json
      }
      distribute_pbc_vendor_charges: {
        Args: { p_file_id: number }
        Returns: Json
      }
      enqueue_notification: {
        Args: {
          p_action?: string
          p_audience: Database["public"]["Enums"]["notification_audience"]
          p_body?: string
          p_entity_id?: string
          p_entity_type?: string
          p_event_type: string
          p_link_path?: string
          p_module_key?: string
          p_operating_tenant_id: number
          p_recipient_user_ids?: string[]
          p_tenant_id: number
          p_title: string
        }
        Returns: Json
      }
      ensure_cashbook_account_for_profile: {
        Args: { p_currency_code?: string; p_profile_id: number }
        Returns: number
      }
      ensure_courier_bdt_bundle: {
        Args: { p_books_tenant_id: number; p_profile_id: number }
        Returns: number
      }
      ensure_default_cargo_company: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      ensure_default_stock_location: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      ensure_default_vendor: { Args: { p_tenant_id: number }; Returns: number }
      ensure_dropship_courier_cod_receivable: {
        Args: { p_order_id: number }
        Returns: undefined
      }
      ensure_dropship_invoice_billed_entry: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      ensure_dropship_tenant_b2b_invoice_at_delivered: {
        Args: { p_order_id: number }
        Returns: Json
      }
      ensure_global_shipment_default_section: {
        Args: { p_shipment_id: number }
        Returns: number
      }
      ensure_pp_bundle_default_box: {
        Args: { p_bundle_id: number; p_tenant_id: number }
        Returns: Json
      }
      ensure_preorder_demand_for_procuring_document: {
        Args: { p_document_id: number; p_document_type: string }
        Returns: undefined
      }
      ensure_shipment_progress_tags: {
        Args: { p_tenant_id: number }
        Returns: {
          category_id: number | null
          color: string
          created_at: string
          created_by_email: string
          group_name: string | null
          id: number
          is_active: boolean
          is_system: boolean
          metadata: NonNullable<Json>
          name: string
          slug: string
          sort_order: number | null
          tenant_id: number | null
          type: string
        }[]
        SetofOptions: {
          from: "*"
          to: "tags"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      ensure_tenant_courier_bdt_bundle: {
        Args: { p_books_tenant_id: number; p_tenant_profile_id: number }
        Returns: number
      }
      ensure_tenant_default_money_profiles: {
        Args: { p_books_tenant_id: number }
        Returns: Json
      }
      fill_preorder_demand_oldest_stock_for_document: {
        Args: {
          p_document_id: number
          p_document_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      fill_preorder_demand_placed_quantities_for_document: {
        Args: {
          p_document_id: number
          p_document_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      finalize_dropship_order_bills_at_delivered: {
        Args: { p_order_id: number }
        Returns: Json
      }
      finalize_dropship_resell_discount_review: {
        Args: { p_lines: Json; p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      finalize_dropship_return: {
        Args: {
          p_actual_return_charge?: number
          p_deduct_from_middle_man?: boolean
          p_items: Json
          p_order_id: number
          p_override_reason?: string
          p_return_ref?: string
        }
        Returns: Json
      }
      finalize_global_shipment: {
        Args: { p_shipment_id: number; p_stock_rows?: Json }
        Returns: Json
      }
      find_active_tenant_by_public_domain: {
        Args: { p_public_domain: string }
        Returns: {
          id: number
          name: string
          public_domain: string
          slug: string
        }[]
      }
      find_active_tenant_by_slug: {
        Args: { p_slug: string }
        Returns: {
          id: number
          name: string
          public_domain: string
          slug: string
        }[]
      }
      find_customer_admin_email_conflict: {
        Args: {
          p_email: string
          p_exclude_billing_profile_id?: number
          p_exclude_customer_group_id?: number
          p_exclude_member_id?: number
          p_tenant_id: number
        }
        Returns: string
      }
      find_customer_create_conflict: {
        Args: {
          p_exclude_customer_group_id?: number
          p_group_name?: string
          p_phone?: string
          p_phone_country_code?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      flag_pp_uk_complaint: {
        Args: {
          p_comment?: string
          p_issue_type: string
          p_parcel_id?: number
          p_purchase_batch_id: number
          p_qty: number
          p_tenant_id: number
        }
        Returns: Json
      }
      fn_currency_minor_units: {
        Args: { p_currency_code: string }
        Returns: number
      }
      fn_provision_kernel_cashbook_currency: {
        Args: {
          p_books_rate?: number
          p_books_tenant_id: number
          p_currency_code: string
          p_point_code?: string
          p_profile_id: number
        }
        Returns: number
      }
      fn_provision_kernel_cashbook_for_profile_row: {
        Args: { p_books_tenant_id: number; p_profile_id: number }
        Returns: number
      }
      fn_provision_profile_cashbook_defaults: {
        Args: { p_books_tenant_id: number; p_profile_id: number }
        Returns: number
      }
      fn_round_currency_amount: {
        Args: { p_amount: number; p_currency_code: string }
        Returns: number
      }
      format_assigned_document_number: {
        Args: {
          p_at?: string
          p_doc_type: string
          p_seq: number
          p_tenant_id: number
        }
        Returns: string
      }
      format_global_stock_condition_code: {
        Args: {
          p_grade_name?: string
          p_grade_slug?: string
          p_grade_tag_id?: number
        }
        Returns: string
      }
      format_global_stock_sku: {
        Args: {
          p_grade_name?: string
          p_grade_slug?: string
          p_grade_tag_id?: number
          p_product_id?: number
          p_shipment_id?: number
          p_shipment_item_id?: number
          p_stock_id: number
        }
        Returns: string
      }
      fulfill_shop_order_to_invoice: {
        Args: { p_order_id: number }
        Returns: undefined
      }
      generate_sales_invoice_number: {
        Args: {
          p_date?: string
          p_invoice_type: Database["public"]["Enums"]["global_invoice_type"]
          p_tenant_id: number
        }
        Returns: string
      }
      generate_shipment_tracking_token: {
        Args: { p_shipment_id: number }
        Returns: string
      }
      generate_shop_order_number: {
        Args: { p_shop_id: number; p_tenant_id: number }
        Returns: string
      }
      generate_thrift_barcodes: {
        Args: { p_inserted_by: string; p_quantity: number; p_tenant_id: number }
        Returns: string[]
      }
      generate_thrift_invoice_number: {
        Args: { p_date?: string; p_tenant_id: number }
        Returns: string
      }
      generate_thrift_return_number: {
        Args: { p_date?: string; p_tenant_id: number }
        Returns: string
      }
      get_active_module_keys_for_tenant: {
        Args: { p_tenant_id: number }
        Returns: string[]
      }
      get_allocation_reconciliation: {
        Args: { p_stock_id: number }
        Returns: {
          allocated_qty: number
          global_qty: number
          is_reconciled: boolean
          stock_id: number
          unallocated_qty: number
        }[]
      }
      get_app_bootstrap_context: {
        Args: {
          p_email?: string
          p_membership_id?: number
          p_tenant_id?: number
        }
        Returns: {
          active_module_keys: string[]
          effective_grants: Json
          is_admin: boolean
          member_email: string
          member_id: number
          member_is_active: boolean
          member_preference: Json
          member_role: Database["public"]["Enums"]["app_role"]
          permission_version: number
          tenant_id: number
          tenant_is_active: boolean
          tenant_name: string
          tenant_preference: Json
          tenant_role_id: number
          tenant_slug: string
        }[]
      }
      get_app_login_bundle: {
        Args: { p_email?: string; p_requested_tenant_slug?: string }
        Returns: Json
      }
      get_app_release_versions: {
        Args: Record<PropertyKey, never>
        Returns: {
          backend_updated_at: string
          backend_version: string
          frontend_updated_at: string
          frontend_version: string
        }[]
      }
      get_available_stock: {
        Args: { p_stock_id: number; p_tenant_id: number }
        Returns: number
      }
      get_bill_desk_row: { Args: { p_bill_id: number }; Returns: Json }
      get_bill_detail_bundle: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_bill_detail_bundles: {
        Args: { p_bill_ids: number[]; p_tenant_id: number }
        Returns: Json
      }
      get_bill_lines_for_bills: {
        Args: { p_bill_ids: number[] }
        Returns: {
          bill_id: number
          books_amount: number
          currency_code: string
          id: number
          line_discount_amount: number
          line_kind: string
          line_meta: Json
          line_total_amount: number
          name_snapshot: string
          quantity: number
          sell_price_amount: number
        }[]
      }
      get_bill_net_balances: { Args: { p_bill_id: number }; Returns: Json }
      get_bills_source_plugs: {
        Args: { p_bill_ids: number[] }
        Returns: {
          ap_shipment_id: number
          id: number
          source_id: string
          source_type: string
        }[]
      }
      get_cashbook_account_balances: {
        Args: {
          p_currency_code?: string
          p_entity_id: number
          p_entity_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_cashbook_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_cashbook_detail_for_staff: {
        Args: {
          p_currency_code?: string
          p_entity_id: number
          p_entity_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_cashbook_entity_statement: {
        Args: {
          p_end_date?: string
          p_entity_id: number
          p_entity_type: string
          p_start_date?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_catalog_shop_order_bill_summary: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_costing_file_by_id: {
        Args: { p_id: number }
        Returns: {
          admin_profit_rate: number
          cargo_rate_1kg: number
          cargo_rate_2kg: number
          conversion_rate: number
          created_at: string
          created_by_email: string
          customer_group_id: number
          default_shipment_id: number
          id: number
          market: string
          name: string
          status: Database["public"]["Enums"]["costing_file_status"]
          tenant_id: number
          updated_at: string
        }[]
      }
      get_courier_unremitted_financial_summary: {
        Args: { p_tenant_id: number }
        Returns: {
          company_wholesale_total: number
          courier_name: string
          courier_service_id: string
          gross_cod_total: number
          middleman_margin_total: number
          order_count: number
        }[]
      }
      get_customer_account_summary_for_staff: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_customer_dashboard_summary: {
        Args: {
          p_shop_type?: Database["public"]["Enums"]["shop_type_enum"]
          p_tenant_id: number
        }
        Returns: Json
      }
      get_customer_report_header: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_customer_shop_order: {
        Args: { p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_dropship_dropshipper_billable_charges: {
        Args: { p_order_id: number }
        Returns: {
          cod: number
          delivery: number
          packing: number
          print: number
        }[]
      }
      get_dropship_finance_hub_data: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_dropship_management_order: {
        Args: { p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_dropship_order_detail_v2: {
        Args: { p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_dropship_review_cart: { Args: { p_shop_id: number }; Returns: Json }
      get_dropship_shop_cart: { Args: { p_shop_id: number }; Returns: Json }
      get_dropship_shop_readiness: {
        Args: { p_shop_id: number }
        Returns: {
          has_access_group_with_price: boolean
          has_active_courier: boolean
          has_billing_profile_linked: boolean
          has_customer_group_with_members: boolean
          has_listing_with_floor: boolean
          ready: boolean
          shop_id: number
        }[]
      }
      get_dropship_wallet_reconciliation_report: {
        Args: { p_tenant_id?: number }
        Returns: Json
      }
      get_effective_grants: {
        Args: { p_tenant_id: number }
        Returns: {
          action: string
          module_key: string
        }[]
      }
      get_effective_item_role: {
        Args: { p_item_id: number; p_user_email: string }
        Returns: string
      }
      get_global_stock_sku: { Args: { p_stock_id: number }; Returns: string }
      get_investor_allocation_detail: {
        Args: {
          p_global_shipment_id: number
          p_investor_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_investor_bootstrap_context: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_investor_capital_report: {
        Args: {
          p_end_date: string
          p_investor_id: number
          p_start_date: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_investor_dashboard_summary: {
        Args: { p_investor_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_investor_portfolio_summary: {
        Args: { p_investor_id: number }
        Returns: Json
      }
      get_koba_cart: {
        Args: { p_customer_group_id?: number; p_tenant_id: number }
        Returns: Json
      }
      get_koba_customer_profile: {
        Args: { p_phone: string; p_tenant_id: number }
        Returns: Json
      }
      get_koba_customers_list: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: {
          address: string
          district: string
          last_order_date: string
          name: string
          phone: string
          thana: string
          total_orders: number
          total_spent: number
        }[]
      }
      get_my_notification_preferences: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_notification_unread_count: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_or_create_shop_cart: { Args: { p_shop_id: number }; Returns: Json }
      get_parent_cash_circulation: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_payee_settlement_summary: {
        Args: {
          p_entity_id: number
          p_entity_type: string
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_payment_profile_for_staff: {
        Args: {
          p_currency_code?: string
          p_entity_id: number
          p_entity_type: string
          p_ledger_limit?: number
          p_pays_limit?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pending_order_qty: {
        Args: { p_allocation_id: number }
        Returns: number
      }
      get_platform_bootstrap_context: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_pp_ap_bill: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_pp_ar_ap_extras_summary: {
        Args: {
          p_customer_group_id: number
          p_exclude_ar_bill_id?: number
          p_line_ids: number[]
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_ar_bill: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_pp_ar_bill_for_customer_print: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_pp_ar_cargo_bill: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_pp_billing_reconciliation_report: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_pp_cargo_company_debit_balance: {
        Args: { p_pp_cargo_group_id: number; p_tenant_id: number }
        Returns: number
      }
      get_pp_cargo_report_detail: {
        Args: {
          p_currency_code?: string
          p_pp_cargo_group_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_cargo_report_list: {
        Args: {
          p_period_mode?: string
          p_period_month?: string
          p_period_year?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_customer_billing_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_pp_customer_report_detail: {
        Args: {
          p_currency_code?: string
          p_pp_customer_group_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_customer_report_list: {
        Args: {
          p_period_mode?: string
          p_period_month?: string
          p_period_year?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_order_line_stage_breakdown: {
        Args: { p_order_line_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_pp_order_lines_by_ids: {
        Args: { p_line_ids: number[]; p_tenant_id: number }
        Returns: Json
      }
      get_pp_order_overview: {
        Args: {
          p_origin_order_number: string
          p_people_group_member_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_purchase_request: {
        Args: { p_request_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_pp_shipment: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_pp_shipment_pnl_report: {
        Args: {
          p_force_refresh?: boolean
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_store_report_detail: {
        Args: { p_store_host: string; p_tenant_id: number }
        Returns: Json
      }
      get_pp_store_report_list: {
        Args: {
          p_period_mode?: string
          p_period_month?: string
          p_period_year?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_supplier_billing_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_pp_supplier_report_detail: {
        Args: {
          p_currency_code?: string
          p_pp_supplier_group_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_pp_supplier_report_list: {
        Args: {
          p_period_mode?: string
          p_period_month?: string
          p_period_year?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_procurement_dashboard_metrics: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_procurement_demand_buy_document: {
        Args: {
          p_cursor_source_id?: number
          p_document_id: number
          p_document_type: string
          p_limit?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_procurement_demand_open_qty: {
        Args: {
          p_source_id: number
          p_source_type: Database["public"]["Enums"]["preorder_demand_source_type"]
        }
        Returns: {
          document_status: string
          open_qty: number
          tenant_id: number
        }[]
      }
      get_product_based_costing_file_details_bundle: {
        Args: {
          p_cargo_rate_kg_gbp?: number
          p_conversion_rate?: number
          p_cursor_id?: number
          p_cursor_sort_order?: number
          p_file_id: number
          p_limit?: number
          p_offer_pricing_mode?: string
          p_profit_rate?: number
          p_vat_rate?: number
        }
        Returns: Json
      }
      get_product_based_costing_file_summary: {
        Args: {
          p_cargo_rate_kg_gbp?: number
          p_conversion_rate?: number
          p_file_id: number
          p_offer_pricing_mode?: string
          p_profit_rate?: number
          p_vat_rate?: number
        }
        Returns: Json
      }
      get_product_for_tenant: {
        Args: { p_id: number; p_tenant_id: number }
        Returns: {
          available_units: number | null
          barcode: string | null
          batch_code_manufacture_date: string | null
          brand: string | null
          category: string | null
          country_of_origin: string | null
          created_at: string
          expire_date: string | null
          hazardous: boolean | null
          id: number
          image_url: string | null
          inserted_by_tenant_id: number | null
          is_available: boolean | null
          languages: string | null
          list_price_amount: number | null
          list_price_currency_id: number | null
          market_code: string | null
          meta: NonNullable<Json>
          minimum_order_quantity: number | null
          name: string | null
          package_weight: number | null
          pallet_qty: number | null
          product_code: string | null
          product_weight: number | null
          reference_cost_amount: number | null
          reference_cost_currency_id: number | null
          source: string | null
          tenant_id: number | null
          units_per_case: number | null
          updated_at: string
          vendor_code: string | null
          vendor_id: number | null
        }
        SetofOptions: {
          from: "*"
          to: "products"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      get_profile_kernel_pay_detail_for_staff: {
        Args: { p_pays_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_proxy_bootstrap_context: {
        Args: {
          p_email?: string
          p_people_group_member_id?: number
          p_tenant_id?: number
        }
        Returns: {
          active_module_keys: string[]
          effective_grants: Json
          is_admin: boolean
          member_email: string
          member_id: number
          member_is_active: boolean
          member_name: string
          member_role: string
          people_group_id: number
          people_group_is_active: boolean
          people_group_name: string
          people_group_type: string
          permission_version: number
          tenant_id: number
          tenant_is_active: boolean
          tenant_name: string
          tenant_role_id: number
          tenant_slug: string
        }[]
      }
      get_recipient_profile_by_phone: {
        Args: { p_phone: string; p_tenant_id: number }
        Returns: Json
      }
      get_sales_invoice_dashboard_metrics: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_shipment_money_kernel_bundle: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      get_shipment_overview_details: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      get_shipment_pnl: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_shipment_public_status: { Args: { p_token: string }; Returns: Json }
      get_shipment_report_outcome_breakdown: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_shipment_report_summary: {
        Args: {
          p_force_refresh?: boolean
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_shipment_settings_finance_bundle: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      get_shop_bootstrap_context: {
        Args: {
          p_customer_group_member_id?: number
          p_email?: string
          p_shop_type?: Database["public"]["Enums"]["shop_type_enum"]
          p_tenant_id?: number
        }
        Returns: {
          active_module_keys: string[]
          customer_group_accent_color: string
          customer_group_id: number
          customer_group_is_active: boolean
          customer_group_name: string
          effective_grants: Json
          is_admin: boolean
          member_email: string
          member_id: number
          member_is_active: boolean
          member_name: string
          member_role: Database["public"]["Enums"]["customer_group_role"]
          permission_version: number
          tenant_id: number
          tenant_is_active: boolean
          tenant_name: string
          tenant_role_id: number
          tenant_slug: string
        }[]
      }
      get_shop_catalog_product_for_customer:
        | {
            Args: {
              p_product_id: number
              p_shop_slug: string
              p_tenant_id: number
            }
            Returns: Json
          }
        | {
            Args: {
              p_listing_id?: number
              p_product_id: number
              p_shop_slug: string
              p_tenant_id: number
            }
            Returns: Json
          }
      get_shop_customer_access_page: {
        Args: { p_shop_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_shop_customer_shell_bundle: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_shop_effective_grants: {
        Args: { p_customer_group_member_id: number; p_tenant_id: number }
        Returns: {
          action: string
          module_key: string
        }[]
      }
      get_shop_order_bill_item_coverage_for_staff: {
        Args: { p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_shop_order_dashboard_metrics: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_shop_order_for_staff: {
        Args: {
          p_items_cursor_created_at?: string
          p_items_cursor_id?: number
          p_items_limit?: number
          p_order_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      get_shop_permissions_for_customer: {
        Args: { p_shop_id: number }
        Returns: {
          can_add_to_cart: boolean
          can_browse: boolean
          can_negotiate: boolean
          can_place_order: boolean
          can_see_buy_price: boolean
          can_see_resell_minimum_price: boolean
          can_see_sell_price: boolean
          can_set_dropship_price: boolean
          can_view_quantity: boolean
        }[]
      }
      get_shop_permissions_for_customer_group: {
        Args: { p_customer_group_id: number; p_shop_id: number }
        Returns: {
          can_add_to_cart: boolean
          can_browse: boolean
          can_negotiate: boolean
          can_place_order: boolean
          can_see_buy_price: boolean
          can_see_resell_minimum_price: boolean
          can_see_sell_price: boolean
          can_set_dropship_price: boolean
          can_view_quantity: boolean
        }[]
      }
      get_shop_setup_bundle: {
        Args: { p_shop_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_shop_storefront_listing_price_calculation: {
        Args: { p_listing_id: number; p_shop_id: number }
        Returns: Json
      }
      get_staff_investor_capital_metrics: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_stock_movement_for_tenant: {
        Args: { p_movement_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_tag_by_slug: {
        Args: {
          p_category_id?: number
          p_code?: string
          p_module_key?: string
          p_slug?: string
        }
        Returns: Json
      }
      get_tenant_cash_in_report: {
        Args: {
          p_end_date?: string
          p_start_date?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_tenant_courier_cod_report: {
        Args: {
          p_courier_service_id?: string
          p_end_date?: string
          p_page?: number
          p_page_size?: number
          p_skip_count?: boolean
          p_start_date?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_tenant_default_expense_profile_id: {
        Args: { p_books_tenant_id: number }
        Returns: number
      }
      get_tenant_default_income_profile_id: {
        Args: { p_books_tenant_id: number }
        Returns: number
      }
      get_tenant_details_by_membership: {
        Args: {
          p_email?: string
          p_role?: Database["public"]["Enums"]["app_role"]
          p_tenant_id: number
        }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number
          preference: Json
          public_domain: string
          slug: string
          updated_at: string
        }[]
      }
      get_tenant_invoice_book_report: {
        Args: {
          p_end_date?: string
          p_invoice_type?: string
          p_issued_by_tenant_id?: number
          p_page?: number
          p_page_size?: number
          p_payment_status?: string
          p_search?: string
          p_skip_count?: boolean
          p_start_date?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_tenant_module_by_id: {
        Args: { p_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          module_key: string
          tenant_id: number
          updated_at: string
        }[]
      }
      get_tenant_month_snapshot_report: {
        Args: { p_month: string; p_tenant_id: number }
        Returns: Json
      }
      get_tenant_permission_version: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      get_tenant_role_detail: { Args: { p_role_id: number }; Returns: Json }
      get_tenant_shipment_profit_report: {
        Args: {
          p_end_date?: string
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_shipment_id?: number
          p_start_date?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_tenant_shipment_report_detail: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_tenant_wallet_liability_report: {
        Args: {
          p_end_date?: string
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_skip_count?: boolean
          p_start_date?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_thrift_customer_sales_risk: {
        Args: { p_phone: string; p_tenant_id: number }
        Returns: Json
      }
      get_thrift_dashboard_metrics: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      get_thrift_sales_report: {
        Args: {
          p_date_from: string
          p_date_to: string
          p_outcome?: string
          p_sale_channel?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      get_thrift_shipment_sales_report: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: Json
      }
      get_vendor_for_tenant: {
        Args: { p_id: number; p_tenant_id: number }
        Returns: {
          address: string | null
          code: string
          created_at: string
          email: string | null
          id: number
          is_default: boolean
          market_code: string
          name: string
          phone: string | null
          tenant_id: number | null
          updated_at: string
          website: string | null
        }
        SetofOptions: {
          from: "*"
          to: "vendors"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      global_shipment_costs_are_locked: {
        Args: {
          p_ship: Omit<
            Database["public"]["Tables"]["global_shipments"]["Row"],
            Database["public"]["Tables"]["global_shipments"]["ComputedFields"]
          >
        }
        Returns: boolean
      }
      global_shipment_item_conflicts_in_section: {
        Args: {
          p_barcode: string
          p_exclude_item_id?: number
          p_product_code: string
          p_product_id: number
          p_section_id: number
          p_shipment_id: number
        }
        Returns: boolean
      }
      global_shipment_stock_is_posted: {
        Args: {
          p_ship: Omit<
            Database["public"]["Tables"]["global_shipments"]["Row"],
            Database["public"]["Tables"]["global_shipments"]["ComputedFields"]
          >
        }
        Returns: boolean
      }
      global_stock_atp_qty: {
        Args: { p_global_stock_id: number }
        Returns: number
      }
      global_stock_hold_qty: {
        Args: { p_global_stock_id: number }
        Returns: number
      }
      grant_costing_file_viewer: {
        Args: { p_costing_file_id: number; p_membership_id: number }
        Returns: {
          costing_file_id: number
          costing_file_viewer_id: number
          created_at: string
          email: string
          is_active: boolean
          membership_id: number
          name: string
          role: Database["public"]["Enums"]["app_role"]
          updated_at: string
        }[]
      }
      handover_pp_bundle_box: {
        Args: { p_box_id: number; p_tenant_id: number }
        Returns: Json
      }
      has_active_app_tenant_membership: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      has_active_tenant_membership: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      has_module_action: {
        Args: { p_action: string; p_module_key: string; p_tenant_id: number }
        Returns: boolean
      }
      has_shop_notification_access: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      hold_draft_sales_bill_stock: {
        Args: { p_bill_id: number }
        Returns: undefined
      }
      hold_shop_grade_stock_for_order: {
        Args: {
          p_grade_tag_id: number
          p_notes?: string
          p_order_id: number
          p_product_id: number
          p_quantity: number
          p_shop_tenant_id: number
          p_tenant_id: number
        }
        Returns: number
      }
      hold_thrift_stock: {
        Args: {
          p_held_by?: string
          p_held_for_name?: string
          p_held_for_phone: string
          p_hold_expires_at?: string
          p_hold_note?: string
          p_stock_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      insert_global_payment_instruments: {
        Args: { p_instruments: Json; p_payment_id: number }
        Returns: undefined
      }
      investor_tenant_can_view: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      investor_uwl_flow_total: {
        Args: { p_flow: string; p_investor_id: number; p_tenant_id: number }
        Returns: number
      }
      investor_uwl_flow_total_range: {
        Args: {
          p_end_date: string
          p_flow: string
          p_investor_id: number
          p_start_date: string
          p_tenant_id: number
        }
        Returns: number
      }
      is_app_tenant_owner: { Args: { p_tenant_id: number }; Returns: boolean }
      is_assigned_costing_file_viewer: {
        Args: { p_costing_file_id: number }
        Returns: boolean
      }
      is_cart_owner: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: boolean
      }
      is_child_tenant: { Args: { p_tenant_id: number }; Returns: boolean }
      is_customer_group_admin_or_negotiator: {
        Args: { p_customer_group_id: number }
        Returns: boolean
      }
      is_customer_group_member: {
        Args: { p_customer_group_id: number }
        Returns: boolean
      }
      is_dropship_courier_ar_bill: {
        Args: {
          p_bill: Omit<
            Database["public"]["Views"]["bills"]["Row"],
            Database["public"]["Views"]["bills"]["ComputedFields"]
          >
        }
        Returns: boolean
      }
      is_internal_costing_file_creator: {
        Args: { p_email: string; p_tenant_id: number }
        Returns: boolean
      }
      is_network_owner: { Args: { p_tenant_id: number }; Returns: boolean }
      is_network_owner_for_email: {
        Args: { p_email: string; p_tenant_id: number }
        Returns: boolean
      }
      is_parent_company: { Args: { p_tenant_id: number }; Returns: boolean }
      is_superadmin: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_tenant_admin: { Args: { p_tenant_id: number }; Returns: boolean }
      is_tenant_manager: { Args: { p_tenant_id: number }; Returns: boolean }
      is_tenant_staff: { Args: { p_tenant_id: number }; Returns: boolean }
      is_valid_e164_phone: { Args: { p_phone: string }; Returns: boolean }
      is_vendor_code_available: {
        Args: { p_code: string; p_exclude_id?: number }
        Returns: boolean
      }
      issue_ap_bill_from_desk: {
        Args: { p_bill_id: number }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      issue_bill: {
        Args: { p_bill_id: number }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      issue_dropship_courier_ar_for_order: {
        Args: { p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      issue_dropship_tenant_b2b_invoice: {
        Args: { p_as_draft?: boolean; p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      issue_retail_bill: { Args: { p_bill_id: number }; Returns: undefined }
      issue_shipment_ap_bill_for_kind: {
        Args: { p_ap_kind: string; p_shipment_id: number }
        Returns: Json
      }
      issue_shipment_ap_bill_v2: {
        Args: { p_bill_id: number; p_shipment_id: number }
        Returns: Json
      }
      issue_shipment_ap_bills: {
        Args: { p_shipment_id: number }
        Returns: number
      }
      issue_shipment_ap_drafts_v2: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      issue_wholesale_bill: {
        Args: { p_bill_id: number; p_items?: Json }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      issue_wholesale_invoice: {
        Args: { p_invoice_id: number; p_items?: Json }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      koba_cart_allowed: { Args: { p_cart_id: number }; Returns: boolean }
      koba_context_access_allowed: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: boolean
      }
      koba_order_allowed: { Args: { p_order_id: number }; Returns: boolean }
      list_allocatable_stock_paginated: {
        Args: {
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_shipment_id?: number
          p_stock_type_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_allocated_stock_for_shop: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_shop_id: number
        }
        Returns: Json
      }
      list_allocations_for_shop_pick:
        | { Args: { p_search?: string; p_shop_id: number }; Returns: Json }
        | {
            Args: { p_shop_id: number; p_tenant_id: number }
            Returns: {
              allocated_quantity: number
              allocation_id: number
              minimum_sell_price_amount: number
              minimum_sell_price_currency_id: number
              product_barcode: string
              product_brand: string
              product_category: string
              product_code: string
              product_id: number
              product_image_url: string
              product_name: string
              shipment_id: number
              shipment_item_id: number
              stock_id: number
              unit_cost_amount: number
            }[]
          }
      list_ap_pay_profile_summaries: {
        Args: { p_search?: string; p_tenant_id: number }
        Returns: Json
      }
      list_app_tenant_members: { Args: { p_tenant_id: number }; Returns: Json }
      list_bd_banks: {
        Args: Record<PropertyKey, never>
        Returns: {
          code: string
          id: number
          name: string
          sort_order: number
          swift_code: string
        }[]
      }
      list_bills_desk_page: {
        Args: {
          p_cursor?: number
          p_from_profile_id?: number
          p_invoice_status?: string
          p_page_size?: number
          p_payment_status?: string
          p_quick_filter?: string
          p_tenant_id: number
          p_to_profile_type?: string
        }
        Returns: Json
      }
      list_bills_for_source: {
        Args: {
          p_ap_shipment_buckets_only?: boolean
          p_include_voided?: boolean
          p_source_id: string
          p_source_key?: string
          p_source_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_books_exchange_rates: {
        Args: {
          p_limit?: number
          p_quote_currency_code?: string
          p_tenant_id: number
        }
        Returns: {
          base_currency_code: string
          id: number
          quote_currency_code: string
          rate: number
          rate_date: string
        }[]
      }
      list_cashbook_entities_for_staff: {
        Args: {
          p_currency_code?: string
          p_entity_type: string
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: {
          available_balance: number
          caption: string
          code: string
          currency_code: string
          entity_id: number
          entity_type: string
          has_wallet_activity: boolean
          locked_balance: number
          name: string
          operating_tenant_id: number
          pending_balance: number
          source_uuid: string
          total_balance: number
        }[]
      }
      list_cashbook_ledger_for_staff: {
        Args: {
          p_entity_id: number
          p_entity_type: string
          p_limit?: number
          p_offset?: number
          p_operating_tenant_id?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: {
          amount: number
          balance_after: number
          base_amount: number
          cashbook_point_id: number
          cashbook_point_name: string
          created_at: string
          currency_code: string
          entity_id: number
          entity_type: string
          exchange_rate: number
          id: string
          is_reversal: boolean
          metadata: Json
          operating_tenant_id: number
          parent_tenant_id: number
          reversed_entry_id: string
          source_id: string
          source_type: string
          type: string
        }[]
      }
      list_catalog_draft_bill_lines: {
        Args: { p_bill_id: number }
        Returns: Json
      }
      list_catalog_refresh_log: {
        Args: { p_limit?: number; p_tenant_id: number }
        Returns: {
          duration_seconds: number
          event_kind: string
          file_name: string
          id: number
          products_updated: number
          ran_at: string
          source: string
          source_url: string
          tenant_id: number
        }[]
      }
      list_cgm_ids_with_overrides: {
        Args: { p_customer_group_id: number }
        Returns: {
          customer_group_member_id: number
        }[]
      }
      list_child_allocation_summary: {
        Args: { p_stock_id: number }
        Returns: {
          allocated_qty: number
          allocation_id: number
          child_tenant_id: number
          child_tenant_name: string
        }[]
      }
      list_child_procurement_lines: {
        Args: {
          p_child_tenant_id?: number
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: {
          barcode: string
          child_tenant_id: number
          child_tenant_name: string
          cost_bdt: number
          image_url: string
          name: string
          price_gbp: number
          product_code: string
          product_id: number
          quantity: number
          reference_label: string
          source_id: number
          source_type: string
        }[]
      }
      list_child_stock_atp: {
        Args: {
          p_child_tenant_id: number
          p_limit?: number
          p_offset?: number
          p_search?: string
        }
        Returns: Json
      }
      list_child_tenant_ids: {
        Args: { p_tenant_id: number }
        Returns: number[]
      }
      list_child_tenant_refs: {
        Args: { p_tenant_ids: number[] }
        Returns: {
          id: number
          name: string
          parent_id: number
        }[]
      }
      list_comments: {
        Args: {
          p_entity_id: string
          p_entity_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_configurable_module_actions: {
        Args: { p_scope: string; p_tenant_id: number }
        Returns: {
          action: string
          description: string
          id: number
          is_active: boolean
          module_key: string
          scope: string
          tenant_configurable: boolean
        }[]
      }
      list_costing_file_items: {
        Args: { p_costing_file_id: number }
        Returns: {
          assigned_shipment_id: number
          auxiliary_price_gbp: number
          cargo_rate: number
          costing_file_id: number
          costing_price_bdt: number
          costing_price_gbp: number
          created_at: string
          created_by_email: string
          customer_profit_rate: number
          delivery_price_gbp: number
          id: number
          image_url: string
          item_price_gbp: number
          name: string
          offer_price_bdt: number
          package_weight: number
          price_in_web_gbp: number
          product_weight: number
          quantity: number
          status: Database["public"]["Enums"]["costing_file_item_status"]
          updated_at: string
          website_url: string
        }[]
      }
      list_costing_file_viewers: {
        Args: { p_costing_file_id: number }
        Returns: {
          costing_file_id: number
          costing_file_viewer_id: number
          created_at: string
          email: string
          is_active: boolean
          membership_id: number
          name: string
          role: Database["public"]["Enums"]["app_role"]
          updated_at: string
        }[]
      }
      list_costing_files_for_actor:
        | {
            Args: { p_customer_group_id?: number; p_tenant_id?: number }
            Returns: {
              created_at: string
              created_by_email: string
              customer_group_id: number
              id: number
              market: string
              name: string
              status: Database["public"]["Enums"]["costing_file_status"]
              tenant_id: number
              updated_at: string
            }[]
          }
        | {
            Args: {
              p_customer_group_id?: number
              p_page?: number
              p_page_size?: number
              p_tenant_id?: number
            }
            Returns: Json
          }
      list_customer_accounts: {
        Args: { p_search?: string; p_tenant_id: number }
        Returns: {
          accent_color: string
          address: string
          admin_name: string
          created_at: string
          customer_group_id: number
          email: string
          group_name: string
          id: number
          is_active: boolean
          member_count: number
          phone: string
          profile_id: number
          wallet_available_balance: number
        }[]
      }
      list_customer_accounts_paginated: {
        Args: {
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_customer_active_carts: {
        Args: { p_tenant_id: number }
        Returns: {
          can_see_buy_price: boolean
          can_see_sell_price: boolean
          cart_id: number
          cart_total: number
          currency_code: string
          currency_id: number
          currency_symbol: string
          item_count: number
          shop_id: number
          shop_logo_url: string
          shop_name: string
          shop_slug: string
          shop_type: string
          updated_at: string
        }[]
      }
      list_customer_group_member_grants: {
        Args: { p_cgm_id: number }
        Returns: {
          action: string
          customer_group_member_id: number
          effect: string
          id: number
          module_key: string
        }[]
      }
      list_customer_group_members_for_staff: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_customer_group_receipts: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_customer_groups_payment_summary: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_only_with_due?: boolean
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_customer_groups_payout_summary: {
        Args: {
          p_customer_group_id?: number
          p_limit?: number
          p_only_with_payable?: boolean
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_customer_report_section: {
        Args: {
          p_cursor?: string
          p_customer_group_id: number
          p_kind: string
          p_limit?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_customer_shop_orders: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_shop_type?: Database["public"]["Enums"]["shop_type_enum"]
          p_status_bucket?: string
          p_tenant_id: number
        }
        Returns: {
          can_see_buy_price: boolean
          can_see_sell_price: boolean
          created_at: string
          currency_symbol: string
          id: number
          is_negotiable_snapshot: boolean
          item_count: number
          order_no: string
          sell_currency_id: number
          shop_id: number
          shop_name: string
          shop_slug: string
          shop_type_snapshot: Database["public"]["Enums"]["shop_type_enum"]
          status: Database["public"]["Enums"]["shop_order_status"]
          total_amount: number
        }[]
      }
      list_customer_shops: {
        Args: { p_tenant_id: number }
        Returns: {
          can_see_buy_price: boolean
          can_see_sell_price: boolean
          categories: Json
          category_ids: number[]
          description: string
          id: number
          is_negotiable: boolean
          name: string
          order_mode: Database["public"]["Enums"]["shop_order_mode_enum"]
          sell_currency_code: string
          sell_currency_id: number
          sell_currency_symbol: string
          shop_type: Database["public"]["Enums"]["shop_type_enum"]
          slug: string
          tenant_id: number
        }[]
      }
      list_customers_report: {
        Args: {
          p_cursor?: string
          p_limit?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_dropship_shop_orders_for_staff: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_status?: string
          p_statuses?: string[]
          p_tenant_id: number
        }
        Returns: {
          cod_charge_amount: number
          cod_collect_amount: number
          collected_cod_amount: number
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          courier_ar_bill_id: number
          courier_ar_invoice_status: string
          courier_awb_number: string
          courier_name: string
          courier_remittance_ref: string
          created_at: string
          created_by_email: string
          customer_group_name: string
          customer_invoice_no: string
          customer_invoice_status: string
          delivery_charge_amount: number
          dropshipper_bill_amount: number
          global_invoice_id: number
          id: number
          order_no: string
          payout_settlement_status: string
          recipient_name: string
          recipient_phone: string
          status: Database["public"]["Enums"]["shop_order_status"]
          tenant_id: number
          tenant_name: string
          total_amount: number
        }[]
      }
      list_global_currencies: {
        Args: Record<PropertyKey, never>
        Returns: {
          code: string
          country: string
          id: number
          minor_units: number
          name: string
          symbol: string
        }[]
      }
      list_global_inventory_items_with_stock: {
        Args: {
          p_filters?: Json
          p_page?: number
          p_page_size?: number
          p_sort_by?: string
          p_sort_order?: string
        }
        Returns: Json
      }
      list_global_invoice_items: {
        Args: { p_invoice_id: number }
        Returns: {
          available_atp: number
          cargo_conversion_rate: number
          cargo_rate: number
          global_stock_id: number
          id: number
          image_url: string
          invoice_id: number
          line_discount_amount: number
          line_face_total_amount: number
          line_total_amount: number
          name_snapshot: string
          ordered_quantity: number
          package_weight: number
          product_conversion_rate: number
          product_weight: number
          purchase_price: number
          quantity: number
          received_weight: number
          recipient_price_amount: number
          return_quantity: number
          sell_price_amount: number
          shipment_id: number
          shipment_item_id: number
          shipment_type: string
          transaction_rate: number
          unit_cost_price: number
        }[]
      }
      list_global_shipments_paginated:
        | {
            Args: {
              p_page?: number
              p_page_size?: number
              p_search?: string
              p_status?: string
              p_tenant_id: number
            }
            Returns: Json
          }
        | {
            Args: {
              p_cargo_company_id?: number
              p_is_archived?: boolean
              p_page?: number
              p_page_size?: number
              p_search?: string
              p_status?: string
              p_tenant_id: number
              p_vendor_id?: number
            }
            Returns: Json
          }
      list_global_stock_allocations_paginated: {
        Args: {
          p_child_tenant_id?: number
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_stock_type_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_global_stocks_cursor: {
        Args: {
          p_availability?: Database["public"]["Enums"]["stock_availability"]
          p_cursor_id?: number
          p_grade_tag_id?: number
          p_group_by?: string
          p_group_key?: string
          p_hide_zero_stock?: boolean
          p_include_total?: boolean
          p_is_sellable?: boolean
          p_limit?: number
          p_location_id?: number
          p_search?: string
          p_shipment_id?: number
          p_shipment_status?: string
          p_stock_type_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_global_stocks_groups: {
        Args: {
          p_availability?: Database["public"]["Enums"]["stock_availability"]
          p_grade_tag_id?: number
          p_group_by: string
          p_hide_zero_stock?: boolean
          p_is_sellable?: boolean
          p_limit?: number
          p_location_id?: number
          p_offset?: number
          p_search?: string
          p_shipment_id?: number
          p_shipment_status?: string
          p_stock_type_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_global_stocks_paginated:
        | {
            Args: {
              p_availability?: Database["public"]["Enums"]["stock_availability"]
              p_hide_zero_stock?: boolean
              p_is_sellable?: boolean
              p_location_id?: number
              p_page?: number
              p_page_size?: number
              p_search?: string
              p_shipment_status?: string
              p_stock_type_id?: number
              p_tenant_id: number
            }
            Returns: Json
          }
        | {
            Args: {
              p_availability?: Database["public"]["Enums"]["stock_availability"]
              p_grade_tag_id?: number
              p_hide_zero_stock?: boolean
              p_is_sellable?: boolean
              p_location_id?: number
              p_page?: number
              p_page_size?: number
              p_search?: string
              p_shipment_id?: number
              p_shipment_status?: string
              p_stock_type_id?: number
              p_tenant_id: number
            }
            Returns: Json
          }
      list_inbound_shipments_workspace: {
        Args: {
          p_cargo_company_id?: number
          p_cursor?: number
          p_include_reference_data?: boolean
          p_is_archived?: boolean
          p_page_size?: number
          p_search?: string
          p_status?: string
          p_tenant_id: number
          p_vendor_id?: number
        }
        Returns: Json
      }
      list_inventory_items_with_stock: {
        Args: {
          p_filters?: Json
          p_page?: number
          p_page_size?: number
          p_sort_by?: string
          p_sort_order?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_investor_allocations: {
        Args: {
          p_investor_id: number
          p_limit?: number
          p_offset?: number
          p_tenant_id: number
        }
        Returns: {
          allocated_cost: number
          computed_profit: number
          cost_share_pct: number
          created_at: string
          global_shipment_id: number
          id: number
          profit_status: string
          shipment_name: string
          shipment_status: string
          total_count: number
        }[]
      }
      list_investor_profiles: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: {
          address: string
          available_balance: number
          created_at: string
          currency_code: string
          deployed_capital: number
          email: string
          id: number
          is_active: boolean
          name: string
          notes: string
          phone: string
          tenant_id: number
          total_capital_in: number
          total_count: number
          total_withdrawn: number
          updated_at: string
        }[]
      }
      list_investor_wallet_activity: {
        Args: {
          p_investor_id?: number
          p_limit?: number
          p_offset?: number
          p_tenant_id: number
        }
        Returns: {
          activity_date: string
          amount: number
          created_at: string
          id: string
          investor_id: number
          method: Database["public"]["Enums"]["investor_payment_method"]
          note: string
          total_count: number
          transaction_type: string
        }[]
      }
      list_invoice_payment_history: {
        Args: { p_invoice_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_kernel_pays_desk: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_side?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_koba_brands_for_tenant: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      list_koba_categories_for_tenant: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      list_koba_orders: {
        Args: {
          p_customer_group_id?: number
          p_page?: number
          p_page_size?: number
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_koba_retail_products: {
        Args: {
          p_brand_id?: number
          p_category_id?: number
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_listable_stock_for_shop: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_shop_id: number
        }
        Returns: Json
      }
      list_membership_grants: {
        Args: { p_membership_id: number }
        Returns: {
          action: string
          created_at: string
          created_by_email: string
          effect: string
          id: number
          membership_id: number
          module_key: string
          updated_at: string
        }[]
      }
      list_membership_ids_with_overrides: {
        Args: { p_tenant_id: number }
        Returns: {
          membership_id: number
        }[]
      }
      list_money_kernel_currencies: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      list_my_admin_tenants: {
        Args: Record<PropertyKey, never>
        Returns: {
          base_currency_code: string
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number
          preference: Json
          public_domain: string
          slug: string
          updated_at: string
        }[]
      }
      list_my_notifications_paginated: {
        Args: {
          p_event_type?: string
          p_page?: number
          p_page_size?: number
          p_tenant_id: number
          p_unread_only?: boolean
        }
        Returns: Json
      }
      list_open_ap_bills_for_profile: {
        Args: { p_profile_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_open_invoices_for_payment: {
        Args: {
          p_customer_group_id?: number
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_open_on_profile: {
        Args: { p_profile_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_payment_methods: {
        Args: Record<PropertyKey, never>
        Returns: {
          category: string
          code: string
          name: string
          scope: string
          sort_order: number
        }[]
      }
      list_pays_for_source: {
        Args: {
          p_source_id: string
          p_source_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_ap_bills: {
        Args: {
          p_limit?: number
          p_side?: string
          p_status_bucket?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_ar_billable_lines: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_pp_ar_bills: {
        Args: {
          p_customer_group_id?: number
          p_kind?: string
          p_limit?: number
          p_status_bucket?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_ar_bills_for_customer_page: {
        Args: {
          p_cursor_id?: number
          p_kind?: string
          p_limit?: number
          p_search?: string
          p_status_bucket?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_ar_bundles_page: {
        Args: {
          p_bundle_kind?: string
          p_counterparty_profile_id?: number
          p_cursor_id?: number
          p_limit?: number
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_ar_credit_notes: {
        Args: { p_parent_bill_ids: number[]; p_tenant_id: number }
        Returns: Json
      }
      list_pp_ar_store_order_groups_page: {
        Args: {
          p_cursor_order_no?: string
          p_cursor_store_host?: string
          p_customer_group_id: number
          p_filter?: string
          p_limit?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_bundle_boxes: {
        Args: { p_bundle_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_pp_order_lines: {
        Args: {
          p_placement_statuses?: string[]
          p_pp_customer_group_id?: number
          p_pp_supplier_group_id?: number
          p_purchase_request_id?: number
          p_shipment_id?: number
          p_stages?: string[]
          p_statuses?: string[]
          p_tenant_id: number
          p_unbilled_ap?: boolean
          p_unbilled_ar?: boolean
          p_url_hosts?: string[]
        }
        Returns: Json
      }
      list_pp_order_lines_for_customer: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      list_pp_order_lines_for_customer_page: {
        Args: {
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_limit?: number
          p_search?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_order_lines_for_request: {
        Args: { p_request_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_pp_order_lines_for_supplier: {
        Args: {
          p_exclude_placement_statuses?: string[]
          p_only_ordered?: boolean
          p_people_group_member_id?: number
          p_placement_statuses?: string[]
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_order_lines_for_supplier_page: {
        Args: {
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_exclude_placement_statuses?: string[]
          p_limit?: number
          p_only_ordered?: boolean
          p_people_group_member_id?: number
          p_placement_statuses?: string[]
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_order_lines_page: {
        Args: {
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_limit?: number
          p_placement_statuses?: string[]
          p_pp_customer_group_id?: number
          p_pp_supplier_group_id?: number
          p_purchase_request_id?: number
          p_shipment_id?: number
          p_stages?: string[]
          p_statuses?: string[]
          p_tenant_id: number
          p_unbilled_ap?: boolean
          p_unbilled_ar?: boolean
          p_url_hosts?: string[]
        }
        Returns: Json
      }
      list_pp_order_lines_staff_filter_options: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      list_pp_order_numbers_for_store_supplier: {
        Args: {
          p_people_group_member_id?: number
          p_supplier_group_id: number
          p_tenant_id: number
          p_url_host: string
        }
        Returns: Json
      }
      list_pp_origin_parcels: {
        Args: { p_supplier_group_id?: number; p_tenant_id: number }
        Returns: Json
      }
      list_pp_parcels_for_order_number: {
        Args: {
          p_exclude_batch_id?: number
          p_origin_order_number: string
          p_people_group_member_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_people_group_members: {
        Args: { p_people_group_id: number; p_tenant_id: number }
        Returns: Json
      }
      list_pp_people_groups: {
        Args: { p_tenant_id: number; p_type: string }
        Returns: Json
      }
      list_pp_purchase_requests: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      list_pp_purchase_requests_for_customer: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      list_pp_purchase_requests_for_customer_page: {
        Args: {
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_limit?: number
          p_search?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_purchase_requests_for_staff_page: {
        Args: {
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_limit?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_shipments: { Args: { p_tenant_id: number }; Returns: Json }
      list_pp_shipments_page: {
        Args: {
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_limit?: number
          p_search?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_store_ap_order_groups_page: {
        Args: {
          p_cursor_sort_key?: string
          p_limit?: number
          p_store_host: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_pp_stores: {
        Args: { p_customer_group_id?: number; p_tenant_id: number }
        Returns: Json
      }
      list_pp_uk_complaints: {
        Args: {
          p_issue_type?: string
          p_order_line_id?: number
          p_status?: string
          p_supplier_group_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_procurement_demand_buy_documents: {
        Args: {
          p_child_tenant_id?: number
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_procurement_demand_group_items: {
        Args: {
          p_cursor_source_id?: number
          p_document_id: number
          p_document_type: string
          p_limit?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_procurement_demand_groups:
        | {
            Args: {
              p_child_tenant_id?: number
              p_limit?: number
              p_offset?: number
              p_procurement_status?: string
              p_search?: string
              p_tenant_id: number
            }
            Returns: Json
          }
        | {
            Args: {
              p_child_tenant_id?: number
              p_limit?: number
              p_offset?: number
              p_procurement_status?: string
              p_profile_id?: number
              p_search?: string
              p_tenant_id: number
            }
            Returns: Json
          }
      list_procurement_fulfill_group_items: {
        Args: {
          p_cursor_source_id?: number
          p_document_id: number
          p_document_type: string
          p_limit?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_procurement_fulfill_groups:
        | {
            Args: {
              p_limit?: number
              p_offset?: number
              p_procurement_status?: string
              p_search?: string
              p_tenant_id: number
            }
            Returns: Json
          }
        | {
            Args: {
              p_limit?: number
              p_offset?: number
              p_procurement_status?: string
              p_profile_id?: number
              p_search?: string
              p_tenant_id: number
            }
            Returns: Json
          }
      list_procurement_shop_order_lines: {
        Args: {
          p_child_tenant_id?: number
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: {
          barcode: string
          child_tenant_id: number
          child_tenant_name: string
          cost_bdt: number
          image_url: string
          name: string
          price_gbp: number
          product_code: string
          product_id: number
          quantity: number
          reference_label: string
          source_id: number
          source_type: string
        }[]
      }
      list_product_based_costing_files: {
        Args: {
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_limit?: number
          p_search?: string
          p_status?: string
          p_tenant_id?: number
        }
        Returns: Json
      }
      list_product_based_costing_items: {
        Args: {
          p_cursor_id?: number
          p_cursor_sort_order?: number
          p_file_id: number
          p_limit?: number
        }
        Returns: Json
      }
      list_product_brands_for_tenant: {
        Args: {
          p_tenant_id: number
          p_vendor_code?: string
          p_vendor_id?: number
        }
        Returns: {
          created_at: string
          id: number
          name: string
          tenant_id: number | null
          updated_at: string
          value: string | null
          vendor_code: string | null
          vendor_id: number | null
        }[]
        SetofOptions: {
          from: "*"
          to: "product_brands"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      list_product_brands_for_tenant_page: {
        Args: {
          p_cursor_id?: number
          p_cursor_name?: string
          p_limit?: number
          p_search?: string
          p_tenant_id: number
          p_vendor_code?: string
          p_vendor_id?: number
        }
        Returns: Json
      }
      list_product_categories_for_tenant: {
        Args: {
          p_tenant_id: number
          p_vendor_code?: string
          p_vendor_id?: number
        }
        Returns: {
          created_at: string
          id: number
          name: string
          tenant_id: number | null
          updated_at: string
          value: string | null
          vendor_code: string | null
          vendor_id: number | null
        }[]
        SetofOptions: {
          from: "*"
          to: "product_categories"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      list_product_categories_for_tenant_page: {
        Args: {
          p_cursor_id?: number
          p_cursor_name?: string
          p_limit?: number
          p_search?: string
          p_tenant_id: number
          p_vendor_code?: string
          p_vendor_id?: number
        }
        Returns: Json
      }
      list_product_recent_shipment_weights: {
        Args: { p_limit?: number; p_product_id: number; p_tenant_id: number }
        Returns: {
          created_at: string
          ordered_quantity: number
          package_weight: number
          product_weight: number
          received_date: string
          shipment_id: number
          shipment_item_id: number
          shipment_name: string
          shipment_status: string
          total_weight: number
        }[]
      }
      list_products_paginated: {
        Args: {
          p_brand?: string
          p_category?: string
          p_cursor_id?: number
          p_cursor_name?: string
          p_is_available?: boolean
          p_limit?: number
          p_market_code?: string
          p_search?: string
          p_search_field?: string
          p_sort_dir?: string
          p_tenant_id?: number
          p_vendor_code?: string
        }
        Returns: Json
      }
      list_profile_activity_for_staff: {
        Args: {
          p_cursor?: string
          p_entity_id: number
          p_entity_type: string
          p_kind?: string
          p_limit?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_related_shop_catalog_products_for_customer: {
        Args: {
          p_limit?: number
          p_product_id: number
          p_shop_slug: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_shipment_items_for_shipments: {
        Args: { p_shipment_ids: number[] }
        Returns: {
          ordered_quantity: number
          package_weight: number
          product_weight: number
          purchase_price: number
          shipment_id: number
        }[]
      }
      list_shipment_outcome_vendor_credits: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      list_shipment_payee_settlements: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      list_shipment_progress_flow_stages: {
        Args: { p_flow_id: number; p_include_archived?: boolean }
        Returns: {
          color: string
          flow_id: number
          flow_stage_id: number
          is_active: boolean
          name: string
          slug: string
          sort_order: number
          tag_id: number
        }[]
      }
      list_shipment_progress_flows: {
        Args: { p_include_archived?: boolean; p_tenant_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          name: string
          slug: string
          stage_count: number
          tenant_id: number
        }[]
      }
      list_shipment_progress_tags: {
        Args: { p_include_archived?: boolean; p_tenant_id: number }
        Returns: {
          category_id: number | null
          color: string
          created_at: string
          created_by_email: string
          group_name: string | null
          id: number
          is_active: boolean
          is_system: boolean
          metadata: NonNullable<Json>
          name: string
          slug: string
          sort_order: number | null
          tenant_id: number | null
          type: string
        }[]
        SetofOptions: {
          from: "*"
          to: "tags"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      list_shipments_paginated: {
        Args: {
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_shop_auto_gift_items: {
        Args: { p_shop_id: number }
        Returns: {
          created_at: string
          gift_cost_amount: number
          gift_cost_charged_to: string | null
          gift_source: string
          id: number
          is_active: boolean
          product_id: number
          quantity: number
          shop_id: number
          tenant_id: number
          updated_at: string
        }[]
        SetofOptions: {
          from: "*"
          to: "shop_auto_gift_items"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      list_shop_customer_stocks: {
        Args: { p_customer_group_id?: number; p_shop_id: number }
        Returns: {
          customer_group_id: number
          id: number
          item_label: string
          product_code: string
          product_id: number
          product_name: string
          quantity_on_hand: number
          shop_id: number
          updated_at: string
        }[]
      }
      list_shop_listing_group_visibility: {
        Args: { p_customer_group_id: number; p_shop_id: number }
        Returns: Json
      }
      list_shop_order_bill_lines_for_product_stock: {
        Args: {
          p_global_stock_id: number
          p_order_id: number
          p_product_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_shop_orders_for_staff: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_shop_id?: number
          p_status?: string
          p_tenant_id: number
        }
        Returns: {
          created_at: string
          customer_group_id: number
          customer_group_name: string
          id: number
          is_negotiable_snapshot: boolean
          item_count: number
          name: string
          order_no: string
          shop_id: number
          shop_name: string
          shop_type_snapshot: Database["public"]["Enums"]["shop_type_enum"]
          status: Database["public"]["Enums"]["shop_order_status"]
          tenant_id: number
          tenant_name: string
          updated_at: string
        }[]
      }
      list_shop_orders_staff_page: {
        Args: {
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_limit?: number
          p_profile_id?: number
          p_search?: string
          p_shop_id?: number
          p_shop_type?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_shop_storefront_listings_for_admin: {
        Args: {
          p_cursor_grade?: string
          p_cursor_listing_id?: number
          p_cursor_name?: string
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_shop_id: number
        }
        Returns: Json
      }
      list_shops: {
        Args: {
          p_active?: boolean
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: {
          allow_delivery: boolean
          buy_currency_id: number
          category_ids: number[]
          created_at: string
          deduct_charges_from_margin: boolean
          deduct_packing_from_margin: boolean
          deduct_print_from_margin: boolean
          default_currency_id: number
          default_packing_charge_amount: number
          default_print_charge_amount: number
          description: string
          display_quantity_add: number
          global_stock_type_id: number
          id: number
          is_active: boolean
          is_negotiable: boolean
          markup_percentage: number
          name: string
          order_mode: Database["public"]["Enums"]["shop_order_mode_enum"]
          pricing_method: string
          quantity_display_mode: string
          sell_currency_id: number
          shop_type: Database["public"]["Enums"]["shop_type_enum"]
          show_stock_quantity: boolean
          slug: string
          tenant_id: number
          tenant_name: string
          total_count: number
          updated_at: string
          vendor_code: string
          vendor_filters: Json
        }[]
      }
      list_shops_app_page: {
        Args: {
          p_active?: boolean
          p_catalog_tenant_id?: number
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_stock_for_order_item_pick: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_order_item_id: number
          p_product_id?: number
          p_search?: string
        }
        Returns: Json
      }
      list_stock_for_pbc_item_pick: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_pbc_item_id: number
          p_product_id?: number
          p_search?: string
        }
        Returns: Json
      }
      list_stock_locations: {
        Args: { p_include_inactive?: boolean; p_tenant_id: number }
        Returns: {
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          is_pickable: boolean
          kind: Database["public"]["Enums"]["stock_location_kind"]
          name: string
          parent_location_id: number | null
          sort_order: number
          tenant_id: number
          updated_at: string
        }[]
        SetofOptions: {
          from: "*"
          to: "stock_locations"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      list_stock_movements: {
        Args: { p_limit?: number; p_offset?: number; p_tenant_id: number }
        Returns: Json
      }
      list_store_product_pricing: {
        Args: {
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_shipment_id?: number
          p_store_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      list_tag_categories: { Args: { p_module_key?: string }; Returns: Json }
      list_tags_for_category: {
        Args: { p_category_id?: number; p_code?: string; p_module_key?: string }
        Returns: Json
      }
      list_task_projects: { Args: { p_tenant_id: number }; Returns: Json }
      list_tasks_cursor: {
        Args: {
          p_assigned_user_id?: string
          p_cursor_created_at?: string
          p_cursor_id?: number
          p_entry_type?: string
          p_limit?: number
          p_overdue?: boolean
          p_priority?: string
          p_project_slug?: string
          p_search?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_tenant_cashbook_currency_rows_for_staff: {
        Args: {
          p_books_tenant_id: number
          p_currency_code?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_tenant_module_submodules_for_superadmin: {
        Args: { p_parent_module_key: string; p_tenant_id: number }
        Returns: {
          created_at: string
          id: number
          is_enabled: boolean
          parent_module_key: string
          submodule_key: string
          tenant_id: number
          updated_at: string
        }[]
      }
      list_tenant_modules_by_tenant: {
        Args: { p_tenant_id?: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          module_key: string
          tenant_id: number
          updated_at: string
        }[]
      }
      list_tenant_role_grants: {
        Args: { p_tenant_role_id: number }
        Returns: {
          action: string
          allowed: boolean
          created_at: string
          id: number
          module_key: string
          tenant_role_id: number
          updated_at: string
          updated_by_email: string
        }[]
      }
      list_tenant_roles: {
        Args: { p_scope: string; p_tenant_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          is_admin: boolean
          is_system: boolean
          name: string
          scope: string
          slug: string
          source_app_role: Database["public"]["Enums"]["app_role"]
          tenant_id: number
          updated_at: string
        }[]
      }
      list_tenant_viewers: {
        Args: { p_tenant_id: number }
        Returns: {
          created_at: string
          email: string
          is_active: boolean
          membership_id: number
          name: string
          role: Database["public"]["Enums"]["app_role"]
          tenant_id: number
          updated_at: string
        }[]
      }
      list_tenants_by_membership: {
        Args: {
          p_email?: string
          p_role?: Database["public"]["Enums"]["app_role"]
          p_tenant_id?: number
        }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number
          preference: Json
          public_domain: string
          slug: string
          updated_at: string
        }[]
      }
      list_tenants_for_superadmin: {
        Args: Record<PropertyKey, never>
        Returns: {
          base_currency_code: string
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number
          preference: Json
          public_domain: string
          slug: string
          updated_at: string
        }[]
      }
      list_thrift_barcodes_paginated: {
        Args: {
          p_is_printed?: number
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_thrift_sales_invoices_paginated: {
        Args: {
          p_delivery_status?: string
          p_page?: number
          p_page_size?: number
          p_payment_status?: string
          p_search?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_thrift_sales_returns_paginated: {
        Args: {
          p_date_from?: string
          p_date_to?: string
          p_has_damaged?: boolean
          p_invoice_id?: number
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_skip_count?: boolean
          p_tenant_id: number
        }
        Returns: Json
      }
      list_thrift_stocks_paginated: {
        Args: {
          p_condition?: string
          p_page?: number
          p_page_size?: number
          p_search?: string
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      list_units_of_measure: {
        Args: Record<PropertyKey, never>
        Returns: {
          code: string
          name: string
          sort_order: number
          symbol: string
          unit_type: string
        }[]
      }
      list_vendor_markets: {
        Args: Record<PropertyKey, never>
        Returns: {
          code: string
          name: string
          region: string
        }[]
      }
      list_vendors_for_tenant: {
        Args: { p_tenant_id: number }
        Returns: {
          address: string | null
          code: string
          created_at: string
          email: string | null
          id: number
          is_default: boolean
          market_code: string
          name: string
          phone: string | null
          tenant_id: number | null
          updated_at: string
          website: string | null
        }[]
        SetofOptions: {
          from: "*"
          to: "vendors"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      lock_global_shipment_costs: {
        Args: { p_shipment_id: number }
        Returns: {
          archived_at: string | null
          assigned_child_tenant_id: number | null
          buckets: NonNullable<Json>
          cargo_company_id: number | null
          cargo_invoice_total: number | null
          closed_at: string | null
          costs_locked: boolean
          costs_locked_at: string | null
          costs_locked_by: string | null
          created_at: string
          flight_boarded_date: string | null
          id: number
          inventory_added: boolean
          is_archived: boolean
          is_closed: boolean
          name: string
          progress_flow_id: number | null
          progress_tag_id: number | null
          public_tracking_token: string | null
          purchase_invoice_total: number | null
          received_date: string | null
          received_weight: number | null
          shipment_cost_currency_id: number | null
          shipment_purchase_currency_id: number | null
          status: string
          stock_ready: boolean
          tenant_id: number
          tenant_shipment_id: number | null
          total_weight_kg: number | null
          type: Database["public"]["Enums"]["global_shipment_type"]
          updated_at: string
          vendor_id: number | null
        }
        SetofOptions: {
          from: "*"
          to: "global_shipments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      map_global_invoice_type_to_sub_type: {
        Args: {
          p_invoice_type: Database["public"]["Enums"]["global_invoice_type"]
        }
        Returns: string
      }
      mark_all_my_notifications_read: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      mark_dropship_order_delivered: {
        Args: { p_order_id: number; p_payload?: Json; p_tenant_id: number }
        Returns: Json
      }
      mark_dropship_order_returned: {
        Args: {
          p_actual_return_charge: number
          p_deduct_from_middle_man: boolean
          p_order_id: number
          p_reason?: string
        }
        Returns: Json
      }
      mark_dropship_order_returned_from_settlement: {
        Args: { p_order_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      mark_notification_read: {
        Args: { p_notification_id: string }
        Returns: Json
      }
      mark_pp_ar_bill_delivered: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      mark_pp_batch_parcel_lost: {
        Args: { p_comment?: string; p_parcel_id: number; p_tenant_id: number }
        Returns: Json
      }
      mark_shop_order_item_shortfall: {
        Args: {
          p_add_to_demand_bucket?: boolean
          p_order_item_id: number
          p_reason?: string
          p_shortfall_qty: number
        }
        Returns: Json
      }
      mark_shop_order_item_unavailable: {
        Args: {
          p_add_to_demand_bucket?: boolean
          p_order_item_id: number
          p_reason?: string
        }
        Returns: Json
      }
      mark_thrift_items_as_sold: {
        Args: {
          p_address: string
          p_cod_charge: number
          p_inserted_by: string
          p_invoice_number: string
          p_invoice_print_charge: number
          p_items: Json
          p_packing_charge: number
          p_phone: string
          p_recipient_name: string
          p_shipping_charge_customer: number
          p_tenant_id: number
          p_transaction_method: Database["public"]["Enums"]["thrift_transaction_method"]
        }
        Returns: number
      }
      membership_email_matches_current_user: {
        Args: { p_membership_email: string }
        Returns: boolean
      }
      membership_has_module_action: {
        Args: { p_action: string; p_module_key: string; p_tenant_id: number }
        Returns: boolean
      }
      membership_has_module_action_for_email: {
        Args: {
          p_action: string
          p_email: string
          p_module_key: string
          p_tenant_id: number
        }
        Returns: boolean
      }
      migrate_legacy_inventory_to_global_stock: {
        Args: { p_tenant_id?: number }
        Returns: Json
      }
      money_kernel_assert_profile_in_tenant: {
        Args: { p_books_tenant_id: number; p_profile_id: number }
        Returns: undefined
      }
      next_document_number: {
        Args: {
          p_at?: string
          p_doc_type: string
          p_sub_type?: string
          p_tenant_id: number
        }
        Returns: string
      }
      next_stock_movement_number: {
        Args: { p_doc_type?: string; p_tenant_id: number }
        Returns: string
      }
      next_tenant_scoped_counter: {
        Args: { p_scope: string; p_tenant_id: number }
        Returns: number
      }
      normalize_bd_mobile: { Args: { p_phone: string }; Returns: string }
      normalize_customer_national_phone: {
        Args: { p_phone: string }
        Returns: string
      }
      normalize_e164_phone: {
        Args: { p_default_country_code?: string; p_phone: string }
        Returns: string
      }
      normalize_pay_settlement_fx: {
        Args: {
          p_base_currency_code?: string
          p_exchange_rate?: number
          p_foreign_amount?: number
          p_instrument_total_bdt: number
          p_settlement_currency_code?: string
        }
        Returns: {
          amount_bdt: number
          exchange_rate: number
          foreign_amount: number
          settlement_currency_code: string
        }[]
      }
      normalize_pbc_procurement_status: {
        Args: { p_status: string }
        Returns: string
      }
      normalize_phone_country_code: {
        Args: { p_code: string }
        Returns: string
      }
      normalize_shop_order_procurement_status: {
        Args: { p_status: Database["public"]["Enums"]["shop_order_status"] }
        Returns: string
      }
      normalize_thrift_phone: { Args: { p_phone: string }; Returns: string }
      notification_inbox_scope_matches: {
        Args: {
          p_books_tenant_id: number
          p_operating_tenant_id: number
          p_tenant_id: number
        }
        Returns: boolean
      }
      notify_catalog_shop_order: {
        Args: {
          p_body?: string
          p_event_type: string
          p_notify_customer: boolean
          p_notify_staff: boolean
          p_order_id: number
          p_title: string
        }
        Returns: undefined
      }
      parent_tenant_has_module_action: {
        Args: { p_action: string; p_module_key: string; p_tenant_id: number }
        Returns: boolean
      }
      parse_global_stock_sku_id: { Args: { p_sku: string }; Returns: number }
      paste_batch_code_items: {
        Args: { p_list_id: number; p_rows: Json; p_start_row_index: number }
        Returns: Json
      }
      patch_bill_dates_from_desk: {
        Args: {
          p_bill_id: number
          p_due_date?: string
          p_invoice_date: string
          p_tenant_id: number
          p_touch_due_date?: boolean
        }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      patch_bill_delivery_note_from_desk: {
        Args: { p_bill_id: number; p_line_batches?: Json; p_tenant_id: number }
        Returns: undefined
      }
      patch_bill_print_from_desk: {
        Args: {
          p_bill_id: number
          p_invoice_brand_id?: number
          p_tenant_id: number
          p_term_ids?: number[]
        }
        Returns: undefined
      }
      patch_catalog_draft_bill_settlement: {
        Args: {
          p_bill_id: number
          p_settlement_kind?: Database["public"]["Enums"]["bill_settlement_kind"]
          p_tenant_id: number
        }
        Returns: Json
      }
      patch_dropship_courier_fees_for_remittance: {
        Args: { p_cod: number; p_delivery: number; p_order_id: number }
        Returns: undefined
      }
      pay_settle_shipment_costs: {
        Args: { p_cost_entry_ids?: number[]; p_shipment_id: number }
        Returns: Json
      }
      pbc_calculated_offer_price_bdt: {
        Args: {
          p_cargo_rate: number
          p_conversion_rate: number
          p_offer_pricing_mode: string
          p_package_weight: number
          p_price_gbp: number
          p_product_weight: number
          p_profit_rate: number
          p_vat_rate: number
        }
        Returns: number
      }
      peek_document_number: {
        Args: {
          p_at?: string
          p_doc_type: string
          p_sub_type?: string
          p_tenant_id: number
        }
        Returns: string
      }
      place_koba_order: {
        Args: {
          p_cod_charge?: number
          p_customer_group_id?: number
          p_delivery_adjustment?: number
          p_extra_profit_company?: number
          p_extra_profit_user?: number
          p_free_delivery?: boolean
          p_invoice_charge?: number
          p_net_order_commission?: number
          p_packing_charge?: number
          p_shipping_address?: string
          p_shipping_district?: string
          p_shipping_name?: string
          p_shipping_phone?: string
          p_shipping_thana?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      place_shop_order_for_procurement: {
        Args: { p_order_id: number }
        Returns: undefined
      }
      pop_demand_bucket_item: {
        Args: {
          p_bucket_item_id: number
          p_popped_into_id: number
          p_popped_into_type: string
        }
        Returns: {
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          name: string
          note: string | null
          popped_at: string | null
          popped_into_id: number | null
          popped_into_type: string | null
          product_code: string | null
          product_id: number
          profile_id: number
          quantity: number
          source_id: number | null
          source_type: Database["public"]["Enums"]["demand_bucket_source_type"]
          status: Database["public"]["Enums"]["demand_bucket_status"]
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "customer_demand_bucket_items"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      pop_demand_bucket_items: {
        Args: {
          p_bucket_item_ids: number[]
          p_popped_into_id: number
          p_popped_into_type: string
        }
        Returns: Json
      }
      post_ap_payout_with_allocations: {
        Args: {
          p_allocations?: Json
          p_cashbook_point_id: number
          p_cashbook_point_pot_id?: number
          p_description?: string
          p_exchange_rate?: number
          p_foreign_amount?: number
          p_from_profile_id?: number
          p_idempotency_key?: string
          p_instruments?: Json
          p_note?: string
          p_paid_on: string
          p_profile_id: number
          p_reference?: string
          p_settlement_currency_code?: string
          p_source_currency_code?: string
          p_tenant_id: number
          p_to_profile_id?: number
          p_transaction_rate?: number
        }
        Returns: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "pays"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      post_ap_payout_with_allocations_snapshot: {
        Args: {
          p_allocations?: Json
          p_cashbook_point_id: number
          p_cashbook_point_pot_id?: number
          p_exchange_rate?: number
          p_foreign_amount?: number
          p_idempotency_key?: string
          p_instruments?: Json
          p_note?: string
          p_paid_on: string
          p_profile_id: number
          p_reference?: string
          p_settlement_currency_code?: string
          p_source_currency_code?: string
          p_tenant_id: number
          p_transaction_rate?: number
        }
        Returns: Json
      }
      post_customer_receipt_with_allocations: {
        Args: {
          p_allocations?: Json
          p_cashbook_point_id?: number
          p_cashbook_point_pot_id?: number
          p_credit_dropship_profit?: boolean
          p_description?: string
          p_exchange_rate?: number
          p_foreign_amount?: number
          p_from_profile_id?: number
          p_idempotency_key?: string
          p_instruments?: Json
          p_note?: string
          p_profile_id: number
          p_received_on: string
          p_reference?: string
          p_settlement_currency_code?: string
          p_shop_order_id?: number
          p_source?: string
          p_source_currency_code?: string
          p_tenant_id: number
          p_to_profile_id?: number
          p_transaction_rate?: number
        }
        Returns: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "pays"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      post_global_invoice: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      post_money_in:
        | {
            Args: {
              p_allocations?: Json
              p_exchange_rate?: number
              p_foreign_amount?: number
              p_idempotency_key?: string
              p_instruments?: Json
              p_note?: string
              p_profile_id: number
              p_received_on: string
              p_reference?: string
              p_settlement_currency_code?: string
              p_shop_order_id?: number
              p_source?: string
              p_tenant_id: number
            }
            Returns: {
              amount: number
              cashbook_point_id: number | null
              cashbook_point_pot_id: number | null
              collection_source: Database["public"]["Enums"]["collection_source_type"]
              counterparty_name: string | null
              created_at: string
              customer_group_id: number | null
              description: string | null
              exchange_rate: number
              foreign_amount: number | null
              from_profile_id: number | null
              id: number
              idempotency_key: string | null
              method: string | null
              note: string | null
              payment_date: string
              profile_id: number | null
              purpose_code: string | null
              quote_currency_code: string
              reference: string | null
              settlement_currency_code: string
              shop_order_id: number | null
              source: string
              source_amount: number | null
              source_currency_code: string | null
              source_id: string | null
              source_type: string | null
              tenant_id: number
              to_profile_id: number | null
              transaction_rate: number | null
              unallocated_amount: number
              voided_at: string | null
            }
            SetofOptions: {
              from: "*"
              to: "pays"
              isOneToOne: true
              isSetofReturn: false
            }
          }
        | {
            Args: {
              p_allocations?: Json
              p_amount?: number
              p_cashbook_point_id?: number
              p_cashbook_point_pot_id?: number
              p_counterparty_name?: string
              p_exchange_rate?: number
              p_foreign_amount?: number
              p_idempotency_key?: string
              p_instruments?: Json
              p_note?: string
              p_profile_id: number
              p_purpose_code?: string
              p_received_on: string
              p_reference?: string
              p_settlement_currency_code?: string
              p_shop_order_id?: number
              p_source?: string
              p_source_currency_code?: string
              p_source_id?: string
              p_source_type?: string
              p_tenant_id: number
              p_transaction_rate?: number
            }
            Returns: {
              amount: number
              cashbook_point_id: number | null
              cashbook_point_pot_id: number | null
              collection_source: Database["public"]["Enums"]["collection_source_type"]
              counterparty_name: string | null
              created_at: string
              customer_group_id: number | null
              description: string | null
              exchange_rate: number
              foreign_amount: number | null
              from_profile_id: number | null
              id: number
              idempotency_key: string | null
              method: string | null
              note: string | null
              payment_date: string
              profile_id: number | null
              purpose_code: string | null
              quote_currency_code: string
              reference: string | null
              settlement_currency_code: string
              shop_order_id: number | null
              source: string
              source_amount: number | null
              source_currency_code: string | null
              source_id: string | null
              source_type: string | null
              tenant_id: number
              to_profile_id: number | null
              transaction_rate: number | null
              unallocated_amount: number
              voided_at: string | null
            }
            SetofOptions: {
              from: "*"
              to: "pays"
              isOneToOne: true
              isSetofReturn: false
            }
          }
      post_money_out:
        | {
            Args: {
              p_allocations?: Json
              p_amount: number
              p_cashbook_point_id?: number
              p_exchange_rate?: number
              p_foreign_amount?: number
              p_idempotency_key?: string
              p_instruments?: Json
              p_note?: string
              p_paid_on: string
              p_profile_id: number
              p_reference?: string
              p_settlement_currency_code?: string
              p_source?: string
              p_source_id?: string
              p_source_type?: string
              p_tenant_id: number
            }
            Returns: {
              amount: number
              cashbook_point_id: number | null
              cashbook_point_pot_id: number | null
              collection_source: Database["public"]["Enums"]["collection_source_type"]
              counterparty_name: string | null
              created_at: string
              customer_group_id: number | null
              description: string | null
              exchange_rate: number
              foreign_amount: number | null
              from_profile_id: number | null
              id: number
              idempotency_key: string | null
              method: string | null
              note: string | null
              payment_date: string
              profile_id: number | null
              purpose_code: string | null
              quote_currency_code: string
              reference: string | null
              settlement_currency_code: string
              shop_order_id: number | null
              source: string
              source_amount: number | null
              source_currency_code: string | null
              source_id: string | null
              source_type: string | null
              tenant_id: number
              to_profile_id: number | null
              transaction_rate: number | null
              unallocated_amount: number
              voided_at: string | null
            }
            SetofOptions: {
              from: "*"
              to: "pays"
              isOneToOne: true
              isSetofReturn: false
            }
          }
        | {
            Args: {
              p_allocations?: Json
              p_amount: number
              p_cashbook_point_id?: number
              p_cashbook_point_pot_id?: number
              p_exchange_rate?: number
              p_foreign_amount?: number
              p_idempotency_key?: string
              p_instruments?: Json
              p_note?: string
              p_paid_on: string
              p_payout_method?: string
              p_profile_id: number
              p_reference?: string
              p_settlement_currency_code?: string
              p_source?: string
              p_source_id?: string
              p_source_type?: string
              p_tenant_id: number
            }
            Returns: {
              amount: number
              cashbook_point_id: number | null
              cashbook_point_pot_id: number | null
              collection_source: Database["public"]["Enums"]["collection_source_type"]
              counterparty_name: string | null
              created_at: string
              customer_group_id: number | null
              description: string | null
              exchange_rate: number
              foreign_amount: number | null
              from_profile_id: number | null
              id: number
              idempotency_key: string | null
              method: string | null
              note: string | null
              payment_date: string
              profile_id: number | null
              purpose_code: string | null
              quote_currency_code: string
              reference: string | null
              settlement_currency_code: string
              shop_order_id: number | null
              source: string
              source_amount: number | null
              source_currency_code: string | null
              source_id: string | null
              source_type: string | null
              tenant_id: number
              to_profile_id: number | null
              transaction_rate: number | null
              unallocated_amount: number
              voided_at: string | null
            }
            SetofOptions: {
              from: "*"
              to: "pays"
              isOneToOne: true
              isSetofReturn: false
            }
          }
        | {
            Args: {
              p_allocations?: Json
              p_amount: number
              p_cashbook_point_id?: number
              p_cashbook_point_pot_id?: number
              p_counterparty_name?: string
              p_exchange_rate?: number
              p_foreign_amount?: number
              p_idempotency_key?: string
              p_instruments?: Json
              p_note?: string
              p_paid_on: string
              p_payout_method?: string
              p_profile_id: number
              p_purpose_code?: string
              p_reference?: string
              p_settlement_currency_code?: string
              p_source?: string
              p_source_id?: string
              p_source_type?: string
              p_tenant_id: number
            }
            Returns: {
              amount: number
              cashbook_point_id: number | null
              cashbook_point_pot_id: number | null
              collection_source: Database["public"]["Enums"]["collection_source_type"]
              counterparty_name: string | null
              created_at: string
              customer_group_id: number | null
              description: string | null
              exchange_rate: number
              foreign_amount: number | null
              from_profile_id: number | null
              id: number
              idempotency_key: string | null
              method: string | null
              note: string | null
              payment_date: string
              profile_id: number | null
              purpose_code: string | null
              quote_currency_code: string
              reference: string | null
              settlement_currency_code: string
              shop_order_id: number | null
              source: string
              source_amount: number | null
              source_currency_code: string | null
              source_id: string | null
              source_type: string | null
              tenant_id: number
              to_profile_id: number | null
              transaction_rate: number | null
              unallocated_amount: number
              voided_at: string | null
            }
            SetofOptions: {
              from: "*"
              to: "pays"
              isOneToOne: true
              isSetofReturn: false
            }
          }
      post_pp_purchase_request: {
        Args: { p_request_id: number; p_tenant_id: number }
        Returns: Json
      }
      post_sales_invoice: { Args: { p_invoice_id: number }; Returns: undefined }
      post_shipment_ap_money_out: {
        Args: {
          p_allocations?: Json
          p_amount: number
          p_cashbook_point_id?: number
          p_exchange_rate?: number
          p_foreign_amount?: number
          p_idempotency_key?: string
          p_instruments?: Json
          p_note?: string
          p_paid_on: string
          p_profile_id: number
          p_reference?: string
          p_settlement_currency_code?: string
          p_shipment_ids: number[]
          p_source?: string
          p_source_id?: string
          p_source_type?: string
          p_tenant_id: number
        }
        Returns: {
          amount: number
          cashbook_point_id: number | null
          cashbook_point_pot_id: number | null
          collection_source: Database["public"]["Enums"]["collection_source_type"]
          counterparty_name: string | null
          created_at: string
          customer_group_id: number | null
          description: string | null
          exchange_rate: number
          foreign_amount: number | null
          from_profile_id: number | null
          id: number
          idempotency_key: string | null
          method: string | null
          note: string | null
          payment_date: string
          profile_id: number | null
          purpose_code: string | null
          quote_currency_code: string
          reference: string | null
          settlement_currency_code: string
          shop_order_id: number | null
          source: string
          source_amount: number | null
          source_currency_code: string | null
          source_id: string | null
          source_type: string | null
          tenant_id: number
          to_profile_id: number | null
          transaction_rate: number | null
          unallocated_amount: number
          voided_at: string | null
        }
        SetofOptions: {
          from: "*"
          to: "pays"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      post_shipment_ap_money_out_snapshot: {
        Args: {
          p_allocations?: Json
          p_cashbook_point_id: number
          p_cashbook_point_pot_id?: number
          p_exchange_rate?: number
          p_foreign_amount?: number
          p_idempotency_key?: string
          p_instruments?: Json
          p_note?: string
          p_paid_on: string
          p_profile_id: number
          p_reference?: string
          p_settlement_currency_code?: string
          p_shipment_ids: number[]
          p_source_currency_code?: string
          p_tenant_id: number
          p_transaction_rate?: number
        }
        Returns: Json
      }
      post_shipment_outcome_stock: {
        Args: { p_shipment_id: number; p_stock_rows?: Json }
        Returns: Json
      }
      post_stock_movement: { Args: { p_movement_id: number }; Returns: Json }
      post_vendor_credit_refund: {
        Args: {
          p_amount: number
          p_cash_location_id?: number
          p_cashbook_point_id?: number
          p_cashbook_point_pot_id?: number
          p_credit_note_id: number
          p_exchange_rate?: number
          p_foreign_amount?: number
          p_note?: string
          p_received_on?: string
          p_settlement_currency_code?: string
          p_source_currency_code?: string
          p_transaction_rate?: number
        }
        Returns: Json
      }
      pp_derive_order_line_status_from_placement: {
        Args: { p_placement: string }
        Returns: string
      }
      pp_recompute_order_line_placement: {
        Args: { p_line_id: number; p_tenant_id: number }
        Returns: undefined
      }
      preorder_demand_invoice_items_stale: {
        Args: {
          p_document_id: number
          p_document_type: string
          p_invoice_id: number
        }
        Returns: boolean
      }
      preview_dropship_courier_payin_settlement: {
        Args: {
          p_cod_charge: number
          p_delivery_charge: number
          p_net_amount: number
          p_order_id: number
        }
        Returns: Json
      }
      preview_dropship_issued_bill_notes_at_deliver: {
        Args: {
          p_cod_override?: number
          p_delivery_override?: number
          p_order_id: number
        }
        Returns: Json
      }
      preview_dropship_issued_bill_notes_at_deliver_for_staff: {
        Args: { p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      preview_tenant_data_purge: {
        Args: {
          p_scope?: string
          p_target_child_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      process_courier_bulk_remittance_batch: {
        Args: { p_batch_id: number }
        Returns: Json
      }
      process_dropship_courier_remittance_uwl: {
        Args: {
          p_courier_charge?: number
          p_net_amount: number
          p_order_id: number
          p_remittance_ref?: string
        }
        Returns: undefined
      }
      process_dropship_shop_order: {
        Args: { p_order_id: number }
        Returns: Json
      }
      process_money_kernel_outbox_batch: {
        Args: { p_limit?: number; p_tenant_id?: number }
        Returns: Json
      }
      process_wholesale_invoice_return: {
        Args: {
          p_invoice_id: number
          p_items: Json
          p_note?: string
          p_payout_account_id?: number
          p_refund_method?: string
          p_return_charge_amount?: number
        }
        Returns: Json
      }
      profile_auto_provisions_cashbook: {
        Args: { p_profile_id: number }
        Returns: boolean
      }
      profile_valid_for_issuer: {
        Args: { p_issued_by_tenant_id: number; p_profile_id: number }
        Returns: boolean
      }
      purge_archived_shipment: { Args: { p_id: number }; Returns: undefined }
      purge_popped_demand_bucket_items: {
        Args: { p_retention_days?: number; p_tenant_id: number }
        Returns: Json
      }
      purge_shop_order_financial_artifacts: {
        Args: { p_order_id: number }
        Returns: undefined
      }
      purge_shop_order_invoice: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      purge_shop_order_wallet_ledger: {
        Args: {
          p_invoice_id?: number
          p_invoice_no?: string
          p_order_id: number
          p_order_no: string
          p_tenant_id: number
        }
        Returns: undefined
      }
      purge_tenant_operational_data: {
        Args: {
          p_confirmation_slug?: string
          p_scope?: string
          p_target_child_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      raise_rpc_problem: {
        Args: { p_code: string; p_details?: Json; p_message: string }
        Returns: undefined
      }
      recalc_shop_display_quantities: {
        Args: { p_shop_id: number }
        Returns: number
      }
      recalculate_customer_report_snapshot: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: Json
      }
      recalculate_product_based_costing_file_offer_prices: {
        Args: { p_file_id: number }
        Returns: undefined
      }
      recalculate_shipment_report_snapshot: {
        Args: { p_shipment_id: number; p_tenant_id: number }
        Returns: {
          arrived_qty: number
          blended_fx_rate: number | null
          cargo_foreign_per_kg: number | null
          computed_by: string | null
          cost_by_currency: NonNullable<Json>
          damaged_qty: number
          foreign_currency: string | null
          freight_cost_bdt: number
          freight_foreign_amount: number | null
          freight_fx_rate: number | null
          goods_cost_bdt: number
          goods_foreign_amount: number | null
          gross_cost_bdt: number
          is_stale: boolean
          last_computed_at: string
          lost_qty: number
          missing_qty: number
          net_cash_profit_bdt: number
          net_cost_bdt: number
          other_qty: number
          product_fx_rate: number | null
          shipment_id: number
          should_arrive: number
          sold_cogs_bdt: number
          sold_qty: number
          tenant_id: number
          total_sell_bdt: number
          unpaid_total_bdt: number
          vendor_credit_bdt: number
          vendor_credit_count: number
          warehouse_remaining: number
          warehouse_stalled: number
          warehouse_value_bdt: number
        }
        SetofOptions: {
          from: "*"
          to: "global_shipment_report_snapshots"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      recalculate_shipment_transaction_rate: {
        Args: { p_shipment_id: number }
        Returns: number
      }
      receive_pp_origin_parcel: {
        Args: { p_items: Json; p_parcel_id: number; p_tenant_id: number }
        Returns: Json
      }
      receive_shop_customer_stock: {
        Args: {
          p_customer_group_id: number
          p_item_label?: string
          p_product_id?: number
          p_quantity: number
          p_shop_id: number
        }
        Returns: Json
      }
      recipient_profile_valid_for_issuer: {
        Args: { p_issued_by_tenant_id: number; p_recipient_profile_id: number }
        Returns: boolean
      }
      recompute_dropship_cod_collect_amount: {
        Args: { p_order_id: number }
        Returns: number
      }
      recompute_global_invoice_payment_status: {
        Args: { p_global_invoice_id: number }
        Returns: undefined
      }
      recompute_global_invoice_totals: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      reconcile_single_order_remittance: {
        Args: { p_courier_charge?: number; p_order_id: number }
        Returns: Json
      }
      record_cashbook_manual_transaction_for_staff: {
        Args: {
          p_action_type: string
          p_amount: number
          p_category?: string
          p_counterparty_entity_id?: number
          p_counterparty_entity_type?: string
          p_currency_code?: string
          p_exchange_rate?: number
          p_note?: string
          p_payment_method?: string
          p_primary_entity_id: number
          p_primary_entity_type: string
          p_reference_id?: string
          p_target_bucket?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      record_dropship_courier_bank_transfer: {
        Args: { p_order_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      record_dropship_courier_remittance: {
        Args: {
          p_bank_trx_id?: string
          p_cashbook_point_id?: number
          p_cod_charge?: number
          p_courier_charge?: number
          p_delivery_charge?: number
          p_method?: string
          p_net_amount: number
          p_note?: string
          p_order_id: number
          p_payment_date?: string
          p_remittance_ref: string
        }
        Returns: Json
      }
      record_dropship_recipient_call_no_answer: {
        Args: { p_order_id: number }
        Returns: Json
      }
      record_investor_capital_adjustment: {
        Args: {
          p_amount: number
          p_date: string
          p_investor_id: number
          p_method: Database["public"]["Enums"]["investor_payment_method"]
          p_note: string
          p_tenant_id: number
        }
        Returns: Json
      }
      record_investor_capital_in: {
        Args: {
          p_amount: number
          p_date: string
          p_investor_id: number
          p_method: Database["public"]["Enums"]["investor_payment_method"]
          p_note: string
          p_tenant_id: number
        }
        Returns: Json
      }
      record_investor_withdrawal_paid: {
        Args: {
          p_amount: number
          p_date: string
          p_investor_id: number
          p_method: Database["public"]["Enums"]["investor_payment_method"]
          p_note: string
          p_tenant_id: number
        }
        Returns: Json
      }
      record_ledger_transaction: {
        Args: {
          p_allow_overdraft?: boolean
          p_amount: number
          p_cashbook_point_id?: number
          p_currency_code?: string
          p_entity_id: number
          p_entity_type: string
          p_exchange_rate?: number
          p_metadata?: Json
          p_operating_tenant_id: number
          p_source_id?: string
          p_source_type?: string
          p_target_bucket?: string
          p_tenant_id: number
          p_type: string
        }
        Returns: Json
      }
      record_pp_bd_warehouse_loss: {
        Args: {
          p_delta_qty: number
          p_shipment_line_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      record_thrift_cod_remittance: {
        Args: {
          p_actor: string
          p_invoice_id: number
          p_notes?: string
          p_outcome?: string
          p_remittance_ref?: string
          p_remitted_amount: number
          p_remitted_at?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      record_vendor_grn_payable: {
        Args: {
          p_amount: number
          p_metadata?: Json
          p_source_id: string
          p_tenant_id: number
          p_vendor_id: number
        }
        Returns: Json
      }
      record_vendor_payment_outflow: {
        Args: {
          p_amount: number
          p_note?: string
          p_payment_method?: string
          p_reference?: string
          p_tenant_id: number
          p_vendor_id: number
        }
        Returns: Json
      }
      refresh_global_shipment_fx_from_ap_payments: {
        Args: { p_shipment_id: number }
        Returns: Json
      }
      refresh_pp_billing_snapshots: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      refresh_shipment_inventory_accounting: {
        Args: { p_shipment_id?: number; p_tenant_id: number }
        Returns: number
      }
      refresh_shipment_investor_profits: {
        Args: { p_global_shipment_id: number }
        Returns: Json
      }
      register_thrift_stock_from_app:
        | {
            Args: {
              p_barcode: string
              p_box_id?: number
              p_brand_name?: string
              p_category_id?: number
              p_color?: string
              p_condition?: string
              p_cost_of_goods_sold?: number
              p_extra_expense_cost?: number
              p_extra_origin_purchase_expense?: number
              p_extra_weight?: number
              p_image_url: string
              p_inserted_by?: string
              p_listed_price?: number
              p_note?: string
              p_origin_purchase_price?: number
              p_product_weight?: number
              p_section?: string
              p_shelf_id?: number
              p_shipment_id: number
              p_size?: string
              p_target_price?: number
              p_tenant_id: number
              p_type_id?: number
            }
            Returns: number
          }
        | {
            Args: {
              p_barcode: string
              p_box_id?: number
              p_brand_name: string
              p_category_id: number
              p_color: string
              p_condition: string
              p_cost_of_goods_sold?: number
              p_extra_origin_purchase_expense?: number
              p_extra_origin_unit_price?: number
              p_extra_weight?: number
              p_image_url: string
              p_inserted_by?: string
              p_listed_price?: number
              p_listed_unit_price?: number
              p_note?: string
              p_origin_purchase_price?: number
              p_origin_unit_price?: number
              p_product_weight?: number
              p_section: string
              p_shelf_id: number
              p_shipment_id: number
              p_size: string
              p_target_price?: number
              p_tenant_id: number
              p_type_id: number
            }
            Returns: number
          }
      release_draft_sales_bill_stock: {
        Args: { p_bill_id: number }
        Returns: undefined
      }
      release_dropship_order_stock: {
        Args: { p_order_id: number; p_restore_display?: boolean }
        Returns: undefined
      }
      release_thrift_stock_hold: {
        Args: { p_stock_id: number; p_tenant_id: number }
        Returns: Json
      }
      remove_dropship_order_gift_item: {
        Args: { p_order_item_id: number }
        Returns: Json
      }
      remove_global_invoice_item: {
        Args: { p_invoice_item_id: number }
        Returns: undefined
      }
      remove_pp_shipment_line: {
        Args: {
          p_order_line_id: number
          p_qty?: number
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      remove_shop_cart_item: { Args: { p_cart_item_id: number }; Returns: Json }
      remove_shop_order_item_stock_pick: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_pick_id: number
          p_search?: string
        }
        Returns: Json
      }
      reorder_shipment_progress_flow_stages: {
        Args: { p_flow_id: number; p_flow_stage_ids: number[] }
        Returns: undefined
      }
      reorder_shipment_progress_tags: {
        Args: { p_tag_ids: number[]; p_tenant_id: number }
        Returns: undefined
      }
      reorder_shipment_sections: {
        Args: { p_section_ids: number[]; p_shipment_id: number }
        Returns: undefined
      }
      resolve_books_tenant_id: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      resolve_costing_file_creator_label: {
        Args: {
          p_created_by_email: string
          p_customer_group_id: number
          p_tenant_id: number
        }
        Returns: string
      }
      resolve_customer_group_notification_user_ids: {
        Args: { p_customer_group_id: number }
        Returns: string[]
      }
      resolve_customer_profile_for_group: {
        Args: { p_customer_group_id: number; p_tenant_id: number }
        Returns: number
      }
      resolve_dropship_courier_ap_bill_id: {
        Args: { p_order_id: number; p_tenant_id: number }
        Returns: number
      }
      resolve_notification_recipient_user_ids: {
        Args: {
          p_action?: string
          p_audience: Database["public"]["Enums"]["notification_audience"]
          p_module_key?: string
          p_operating_tenant_id: number
          p_recipient_user_ids?: string[]
          p_tenant_id: number
        }
        Returns: string[]
      }
      resolve_parent_tenant_id: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      resolve_pp_uk_complaint: {
        Args: {
          p_comment?: string
          p_complaint_id: number
          p_liability_party?: string
          p_refunded_amount?: number
          p_resolution: string
          p_tenant_id: number
        }
        Returns: Json
      }
      resolve_shipment_item_for_shop_order_product: {
        Args: {
          p_books_tenant_id: number
          p_product_id: number
          p_shop_order_item_id: number
        }
        Returns: Json
      }
      resolve_shop_can_see_buy_price: {
        Args: {
          p_access_can_see_buy_price: boolean
          p_access_can_see_sell_price: boolean
          p_profile_default_can_see_buy_price: boolean
          p_profile_default_can_see_sell_price: boolean
          p_shop_type: Database["public"]["Enums"]["shop_type_enum"]
        }
        Returns: boolean
      }
      resolve_shop_customer_tier_sell_amount: {
        Args: {
          p_list_sell_amount: number
          p_listing_id: number
          p_listing_sell_amount: number
          p_minimum_sell_amount: number
          p_price_tier_code: string
        }
        Returns: number
      }
      resolve_shop_order_item_landed_cost: {
        Args: {
          p_cost_price_amount?: number
          p_global_stock_id: number
          p_unit_list_price_amount?: number
        }
        Returns: number
      }
      resolve_tenant_base_currency_code: {
        Args: { p_tenant_id: number }
        Returns: string
      }
      resolve_tenant_for_entry: {
        Args: { p_hostname?: string; p_slug?: string }
        Returns: {
          id: number
          name: string
          public_domain: string
          slug: string
        }[]
      }
      resolve_thrift_barcode: {
        Args: { p_scanned_value: string; p_tenant_id: number }
        Returns: {
          barcode_id: string
          status: string
        }[]
      }
      resolve_thrift_barcode_id_internal: {
        Args: { p_scanned_value: string; p_tenant_id: number }
        Returns: string
      }
      restamp_global_shipment_on_hand: {
        Args: { p_outcome_id?: number; p_shipment_id?: number }
        Returns: Json
      }
      return_shipment_to_vendor: {
        Args: { p_items_qty: Json; p_outcome: string; p_shipment_id: number }
        Returns: Json
      }
      reverse_cashbook_ledger_entry_for_staff: {
        Args: {
          p_ledger_entry_id: string
          p_reason: string
          p_reference_id?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      reverse_committed_sales_bill_stock: {
        Args: { p_bill_id: number }
        Returns: number
      }
      reverse_pay:
        | { Args: { p_payment_id: number }; Returns: undefined }
        | {
            Args: { p_payment_id: number; p_reason?: string }
            Returns: undefined
          }
      revert_thrift_sales_invoice: {
        Args: {
          p_force?: boolean
          p_invoice_id: number
          p_notes?: string
          p_reason: string
          p_return_courier_amount?: number
          p_reverted_by?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      revise_global_shipment_costs: {
        Args: { p_entries: Json; p_shipment_id: number }
        Returns: Json
      }
      revoke_costing_file_viewer: {
        Args: { p_costing_file_id: number; p_membership_id: number }
        Returns: {
          costing_file_id: number
          costing_file_viewer_id: number
          created_at: string
          membership_id: number
          updated_at: string
        }[]
      }
      revoke_shipment_tracking_token: {
        Args: { p_shipment_id: number }
        Returns: undefined
      }
      round_bdt_up_to_zero_or_five: {
        Args: { p_value: number }
        Returns: number
      }
      rpc_add_bills_to_bundle: {
        Args: { p_bill_ids: number[]; p_bundle_id: number; p_tenant_id: number }
        Returns: Json
      }
      rpc_allocate_invoice_no: {
        Args: { p_kind: string; p_tenant_id: number }
        Returns: string
      }
      rpc_apply_document_settlement: {
        Args: {
          p_amount: number
          p_idempotency_key?: string
          p_source_bill_id: number
          p_target_bill_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_cash_accounts_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_close_cash_bundle: {
        Args: {
          p_bundle_id: number
          p_idempotency_key?: string
          p_meta?: Json
          p_profile_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_collect_and_pay_bills: {
        Args: {
          p_allocations: Json
          p_amount: number
          p_books_rate?: number
          p_bundle_debits?: Json
          p_collect_meta?: Json
          p_currency_code?: string
          p_deposit_amount?: number
          p_from_pot_id?: number
          p_idempotency_key?: string
          p_location_code?: string
          p_meta?: Json
          p_payer_profile_id: number
          p_tenant_id: number
          p_to_pot_id?: number
        }
        Returns: Json
      }
      rpc_collection_log_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_create_bill: { Args: { p_payload: Json }; Returns: Json }
      rpc_create_bill_bundle: {
        Args: {
          p_bill_ids?: number[]
          p_bundle_kind?: string
          p_counterparty_profile_id?: number
          p_currency_code?: string
          p_meta?: Json
          p_note?: string
          p_tenant_id: number
          p_title?: string
        }
        Returns: Json
      }
      rpc_create_cash_location: {
        Args: {
          p_code?: string
          p_default_currency_code?: string
          p_name: string
          p_profile_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_create_collection_log: { Args: { p_payload: Json }; Returns: Json }
      rpc_daily_collection_log: {
        Args: { p_from_date?: string; p_tenant_id: number; p_to_date?: string }
        Returns: Json
      }
      rpc_delete_cash_location: {
        Args: { p_location_id: number; p_tenant_id: number }
        Returns: Json
      }
      rpc_deposit: {
        Args: {
          p_amount: number
          p_books_rate?: number
          p_currency_code?: string
          p_idempotency_key?: string
          p_location_code?: string
          p_meta?: Json
          p_pot_id?: number
          p_profile_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_deposit_batch: {
        Args: {
          p_batch_idempotency_key: string
          p_books_rate?: number
          p_currency_code?: string
          p_lines: Json
          p_location_code?: string
          p_pot_id?: number
          p_profile_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_dropship_orders_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_ensure_external_profile: {
        Args: { p_tenant_id: number }
        Returns: number
      }
      rpc_fx_realized_summary: {
        Args: { p_from_date?: string; p_tenant_id: number; p_to_date?: string }
        Returns: Json
      }
      rpc_fx_unrealized_revaluation: {
        Args: { p_as_of_date?: string; p_tenant_id: number }
        Returns: Json
      }
      rpc_get_bill: {
        Args: { p_bill_id: number; p_include?: string[]; p_tenant_id: number }
        Returns: Json
      }
      rpc_get_bill_bundle: {
        Args: { p_bundle_id: number; p_tenant_id: number }
        Returns: Json
      }
      rpc_get_pot_balance: {
        Args: {
          p_currency?: string
          p_entity_id?: number
          p_entity_type?: string
          p_pot_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_get_pot_balances: {
        Args: {
          p_currencies?: string[]
          p_entity_ids?: number[]
          p_entity_type?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_issue_bill: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      rpc_list_bill_bundles: {
        Args: {
          p_bundle_kind?: string
          p_counterparty_profile_id?: number
          p_limit?: number
          p_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_list_bill_kinds: { Args: Record<PropertyKey, never>; Returns: Json }
      rpc_list_collection_logs: {
        Args: {
          p_cursor?: Json
          p_from_date?: string
          p_limit?: number
          p_search?: string
          p_tab?: string
          p_tenant_id: number
          p_to_date?: string
        }
        Returns: Json
      }
      rpc_list_profile_cashbook_bundles: {
        Args: { p_profile_id: number; p_tenant_id: number }
        Returns: Json
      }
      rpc_pay_bill: {
        Args: {
          p_amount: number
          p_bill_id: number
          p_from_pot_id: number
          p_idempotency_key?: string
          p_meta?: Json
          p_payer_profile_id: number
          p_tenant_id: number
          p_to_pot_id?: number
        }
        Returns: Json
      }
      rpc_pay_bills: {
        Args: {
          p_allocations: Json
          p_amount: number
          p_bundle_debits?: Json
          p_from_pot_id: number
          p_idempotency_key?: string
          p_meta?: Json
          p_payer_profile_id: number
          p_tenant_id: number
          p_to_pot_id?: number
        }
        Returns: Json
      }
      rpc_problem_json: {
        Args: { p_code: string; p_details?: Json; p_message: string }
        Returns: Json
      }
      rpc_profile_transactions: {
        Args: {
          p_bill_id?: number
          p_currency_code?: string
          p_cursor?: Json
          p_from_date?: string
          p_include_voided?: boolean
          p_kind?: string
          p_limit?: number
          p_pot_id?: number
          p_profile_id: number
          p_tenant_id: number
          p_to_date?: string
        }
        Returns: Json
      }
      rpc_provision_cashbook_currency:
        | {
            Args: {
              p_currency_code: string
              p_point_code?: string
              p_profile_id: number
              p_tenant_id: number
            }
            Returns: Json
          }
        | {
            Args: {
              p_books_rate?: number
              p_currency_code: string
              p_point_code?: string
              p_profile_id: number
              p_tenant_id: number
            }
            Returns: Json
          }
      rpc_provision_tenant_cashbook: {
        Args: { p_currency_code?: string; p_tenant_id: number }
        Returns: Json
      }
      rpc_proxy_purchase_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_query_bills: {
        Args: {
          p_changed_since?: string
          p_counterparty_profile_id?: number
          p_counterparty_tenant_id?: number
          p_cursor?: Json
          p_due_before?: string
          p_from_date?: string
          p_group_by?: string
          p_has_due?: boolean
          p_include?: string[]
          p_include_voided?: boolean
          p_invoice_no?: string
          p_kinds?: string[]
          p_limit?: number
          p_order_by?: string
          p_parent_bill_id?: number
          p_source_id?: string
          p_source_key?: string
          p_source_type?: string
          p_statuses?: string[]
          p_tenant_id: number
          p_to_date?: string
        }
        Returns: Json
      }
      rpc_realize_collection_log: { Args: { p_payload: Json }; Returns: Json }
      rpc_remove_bill_from_bundle: {
        Args: { p_bill_id: number; p_bundle_id: number; p_tenant_id: number }
        Returns: Json
      }
      rpc_revert_pays: {
        Args: {
          p_idempotency_key?: string
          p_pays_id: number
          p_reason: string
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_rollover_bill_bundle: {
        Args: {
          p_bundle_id: number
          p_note?: string
          p_target_bundle_id?: number
          p_tenant_id: number
          p_title?: string
        }
        Returns: Json
      }
      rpc_shipments_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_shop_orders_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_tasks_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_transfer_p2p: {
        Args: {
          p_amount: number
          p_from_pot_id: number
          p_idempotency_key?: string
          p_meta?: Json
          p_tenant_id: number
          p_to_pot_id: number
        }
        Returns: Json
      }
      rpc_transfer_same_profile: {
        Args: {
          p_amount: number
          p_from_pot_id: number
          p_idempotency_key?: string
          p_meta?: Json
          p_tenant_id: number
          p_to_pot_id: number
        }
        Returns: Json
      }
      rpc_unpaid_bills_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_unsold_stock_dashboard_summary: {
        Args: { p_tenant_id: number }
        Returns: Json
      }
      rpc_update_bill_bundle: {
        Args: {
          p_bundle_id: number
          p_meta?: Json
          p_note?: string
          p_status?: string
          p_tenant_id: number
          p_title?: string
        }
        Returns: Json
      }
      rpc_update_cash_location: {
        Args: {
          p_default_currency_code?: string
          p_location_id: number
          p_name: string
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_update_collection_log: {
        Args: { p_action: string; p_id: number; p_payload?: Json }
        Returns: Json
      }
      rpc_update_draft_bill_discounts: {
        Args: {
          p_bill_discount_amount?: number
          p_bill_id: number
          p_line_discounts?: Json
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_update_draft_bill_v2: {
        Args: { p_bill_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      rpc_update_pays: {
        Args: {
          p_amount: number
          p_bill_id?: number
          p_from_pot_id: number
          p_idempotency_key?: string
          p_kind: string
          p_meta?: Json
          p_pays_id: number
          p_reason?: string
          p_refs?: Json
          p_tenant_id: number
          p_to_pot_id: number
        }
        Returns: Json
      }
      rpc_void_bill: {
        Args: {
          p_bill_id: number
          p_reason?: string
          p_reverse_payments?: boolean
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_void_document_settlement: {
        Args: {
          p_reason?: string
          p_settlement_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_void_pays: {
        Args: { p_pays_id: number; p_reason?: string; p_tenant_id: number }
        Returns: Json
      }
      rpc_withdraw: {
        Args: {
          p_amount: number
          p_currency_code?: string
          p_idempotency_key?: string
          p_meta?: Json
          p_pot_id?: number
          p_profile_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      rpc_write_off_bill: {
        Args: {
          p_amount: number
          p_bill_id: number
          p_reason: string
          p_tenant_id: number
        }
        Returns: Json
      }
      save_bill_brand_term_for_staff: {
        Args: {
          p_body_html?: string
          p_invoice_brand_id: number
          p_kind?: Database["public"]["Enums"]["bill_brand_term_kind"]
          p_sort_order?: number
          p_tenant_id: number
          p_term_id?: number
          p_title?: string
        }
        Returns: Json
      }
      save_dropship_management_list_settlement: {
        Args: { p_order_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      save_dropship_settlement_draft: {
        Args: { p_order_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      save_global_shipment_cost_entries: {
        Args: {
          p_delete_ids?: number[]
          p_entries: Json
          p_received_weight?: number
          p_shipment_id: number
          p_total_weight_kg?: number
        }
        Returns: Json
      }
      save_invoice_brand_for_staff: {
        Args: {
          p_address?: string
          p_branch?: string
          p_brand_id?: number
          p_email?: string
          p_name?: string
          p_phone?: string
          p_store?: string
          p_tenant_id: number
          p_whatsapp?: string
        }
        Returns: Json
      }
      save_my_push_subscription: {
        Args: { p_fcm_token: string; p_platform?: string }
        Returns: Json
      }
      save_pp_bundle_box_lines: {
        Args: { p_box_id: number; p_lines: Json; p_tenant_id: number }
        Returns: Json
      }
      search_sales_invoice_stock: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: {
          allocation_rank: number
          available_atp: number
          barcode: string
          global_stock_id: number
          holding_tenant_id: number
          holding_tenant_name: string
          image_url: string
          is_allocated_to_tenant: boolean
          location_id: number
          location_name: string
          name: string
          product_code: string
          product_id: number
          quantity: number
          shipment_id: number
          shipment_item_id: number
          shipment_name: string
          stock_created_at: string
          suggested_sell_price: number
          unit_cost_price: number
        }[]
      }
      search_shop_catalog_for_customer: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      search_stock_network: {
        Args: {
          p_context_tenant_id: number
          p_exclude_zero_qty?: boolean
          p_limit?: number
          p_mode?: string
          p_offset?: number
          p_product_id?: number
          p_search?: string
          p_search_field?: string
          p_shipment_id?: number
          p_status?: string
        }
        Returns: {
          allocated_qty: number
          available_atp: number
          barcode: string
          box_damage_qty: number
          box_less_qty: number
          cargo_conversion_rate: number
          cargo_rate: number
          excellent_qty: number
          expired_qty: number
          global_qty: number
          global_stock_id: number
          holding_tenant_id: number
          holding_tenant_name: string
          image_url: string
          is_own_tenant: boolean
          is_pickable: boolean
          location_id: number
          location_name: string
          name: string
          ordered_quantity: number
          package_weight: number
          parent_tenant_id: number
          product_code: string
          product_conversion_rate: number
          product_group_key: string
          product_id: number
          product_weight: number
          purchase_price: number
          received_weight: number
          reserved_qty: number
          shipment_id: number
          shipment_item_id: number
          shipment_name: string
          shipment_type: string
          sort_rank: number
          stolen_qty: number
          total_qty: number
          transaction_rate: number
        }[]
      }
      search_thrift_available_stocks_for_sale: {
        Args: {
          p_customer_phone?: string
          p_limit?: number
          p_search?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      seed_tenant_roles_and_grants: {
        Args: { p_tenant_id: number }
        Returns: undefined
      }
      set_catalog_draft_bill_stock_qtys: {
        Args: {
          p_bill_id: number
          p_lines: Json
          p_order_item_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      set_default_shipment_progress_flow: {
        Args: { p_flow_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          name: string
          slug: string
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "shipment_progress_flows"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      set_default_stock_location: {
        Args: { p_id: number }
        Returns: {
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          is_pickable: boolean
          kind: Database["public"]["Enums"]["stock_location_kind"]
          name: string
          parent_location_id: number | null
          sort_order: number
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "stock_locations"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      set_global_shipment_progress_tag: {
        Args: { p_shipment_id: number; p_tag_id?: number }
        Returns: Json
      }
      set_notification_dispatch_settings: {
        Args: { p_functions_url: string; p_service_role_key: string }
        Returns: undefined
      }
      set_pp_bundle_box_weight: {
        Args: { p_box_id: number; p_tenant_id: number; p_weight_kg: number }
        Returns: Json
      }
      set_pp_shipment_line_qty: {
        Args: {
          p_order_line_id: number
          p_qty: number
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      set_pp_shipment_line_receive: {
        Args: {
          p_cargo_handoff_lost_qty?: number
          p_cargo_received_qty?: number
          p_claim_amount?: number
          p_flight_lost_qty?: number
          p_liability_party?: string
          p_local_damaged_qty?: number
          p_local_received_qty?: number
          p_order_line_id: number
          p_returned_to_uk_qty?: number
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      set_preorder_demand_vendor_for_document: {
        Args: {
          p_document_id: number
          p_document_type: string
          p_tenant_id: number
          p_vendor_id: number
        }
        Returns: Json
      }
      set_session_tenant: { Args: { p_tenant_id: number }; Returns: Json }
      set_shipment_progress_flow: {
        Args: { p_flow_id: number; p_shipment_id: number }
        Returns: Json
      }
      set_shipment_progress_stage: {
        Args: { p_shipment_id: number; p_tag_id?: number }
        Returns: Json
      }
      set_shop_listing_group_visibility: {
        Args: {
          p_customer_group_id: number
          p_listing_id: number
          p_shop_id: number
          p_visible: boolean
        }
        Returns: Json
      }
      set_tenant_module_submodule_for_superadmin: {
        Args: {
          p_is_enabled: boolean
          p_parent_module_key: string
          p_submodule_key: string
          p_tenant_id: number
        }
        Returns: {
          created_at: string
          id: number
          is_enabled: boolean
          parent_module_key: string
          submodule_key: string
          tenant_id: number
          updated_at: string
        }[]
      }
      settle_dropship_courier_ap_via_cod_retention: {
        Args: {
          p_amount: number
          p_ap_bill_id: number
          p_order_id: number
          p_receipt_payment_id?: number
          p_remittance_ref: string
        }
        Returns: number
      }
      settle_dropship_courier_ar_from_remittance: {
        Args: {
          p_ar_bill_id: number
          p_order_id: number
          p_order_no: string
          p_receipt_payment_id?: number
          p_remittance_ref: string
        }
        Returns: number
      }
      settle_pp_cargo_claim_debit: {
        Args: { p_claim_id: number; p_tenant_id: number }
        Returns: Json
      }
      settle_shipment_payee: {
        Args: {
          p_action: string
          p_amount: number
          p_entity_id: number
          p_entity_type: string
          p_exchange_rate?: number
          p_shipment_id: number
        }
        Returns: Json
      }
      ship_dropship_order_and_issue_merchant_bill: {
        Args: { p_order_id: number; p_tenant_id: number }
        Returns: Json
      }
      shipment_ap_bucket_paid_totals: {
        Args: { p_ap_kind: string; p_shipment_id: number }
        Returns: Json
      }
      shop_catalog_meets_min_available_units: {
        Args: {
          p_min_available_units: number
          p_product_available_units: number
        }
        Returns: boolean
      }
      shop_order_item_delivery_sell_price: {
        Args: {
          p_customer_sell_price_amount?: number
          p_final_price_amount: number
          p_is_negotiable_snapshot: boolean
          p_staff_offer_amount: number
          p_unit_list_price_amount?: number
          p_unit_sell_price_amount?: number
        }
        Returns: number
      }
      shop_order_item_demand_buy_unit_price: {
        Args: {
          p_cost_price_amount: number
          p_customer_sell_price_amount?: number
          p_final_price_amount?: number
          p_is_negotiable_snapshot?: boolean
          p_reference_cost_amount: number
          p_staff_offer_amount?: number
          p_unit_list_price_amount: number
          p_unit_sell_price_amount?: number
        }
        Returns: number
      }
      shop_padded_display_quantity: {
        Args: { p_add?: number; p_real: number }
        Returns: number
      }
      shop_product_grade_available_units: {
        Args: {
          p_grade_tag_id?: number
          p_product_id: number
          p_shop_tenant_id: number
        }
        Returns: number
      }
      shop_product_grade_avg_landed_cost: {
        Args: {
          p_grade_tag_id: number
          p_product_id: number
          p_shop_tenant_id: number
        }
        Returns: number
      }
      shop_shipment_alloc_visible_to_tenant: {
        Args: { p_assigned_child_tenant_id: number; p_shop_tenant_id: number }
        Returns: boolean
      }
      show_limit: { Args: Record<PropertyKey, never>; Returns: number }
      show_trgm: { Args: { "": string }; Returns: string[] }
      soft_delete_comment: {
        Args: { p_comment_id: number; p_tenant_id: number }
        Returns: Json
      }
      soft_delete_task: {
        Args: { p_task_id: number; p_tenant_id: number }
        Returns: Json
      }
      soft_delete_tasks_for_staff: {
        Args: { p_task_ids: number[]; p_tenant_id: number }
        Returns: Json
      }
      staff_add_to_shop_cart: {
        Args: {
          p_customer_group_id: number
          p_customer_sell_price_amount?: number
          p_customer_sell_price_currency_id?: number
          p_global_stock_allocation_id?: number
          p_global_stock_id?: number
          p_product_id: number
          p_quantity?: number
          p_shop_id: number
        }
        Returns: Json
      }
      staff_assert_dropship_cart_item_access: {
        Args: { p_cart_item_id: number }
        Returns: {
          cart_id: number
          customer_group_id: number
          shop_id: number
          tenant_id: number
        }[]
      }
      staff_close_catalog_procurement: {
        Args: { p_order_id: number }
        Returns: Json
      }
      staff_close_pbc_procurement: {
        Args: { p_file_id: number }
        Returns: Json
      }
      staff_counter_offer: {
        Args: { p_items: Json; p_order_id: number }
        Returns: undefined
      }
      staff_create_dropship_order: {
        Args: {
          p_cod_charge_amount?: number
          p_customer_group_id: number
          p_delivery_charge_amount?: number
          p_delivery_instructions?: string
          p_discount_amount?: number
          p_is_prepaid?: boolean
          p_items: Json
          p_packing_charge_amount?: number
          p_print_charge_amount?: number
          p_profile_id?: number
          p_recipient_name: string
          p_recipient_pays_cod?: boolean
          p_recipient_pays_delivery?: boolean
          p_recipient_phone: string
          p_recipient_phone_secondary?: string
          p_shipping_address: string
          p_shipping_district?: string
          p_shipping_post_code?: string
          p_shipping_thana?: string
          p_shop_id: number
        }
        Returns: Json
      }
      staff_create_vendor_catalog_order: {
        Args: {
          p_create_mode?: string
          p_customer_group_id: number
          p_hidden_from_customer?: boolean
          p_initial_status?: string
          p_items: Json
          p_order_name?: string
          p_profile_id?: number
          p_rates?: Json
          p_recorded_at?: string
          p_shop_id: number
        }
        Returns: Json
      }
      staff_finalize_catalog_prices: {
        Args: { p_items: Json; p_order_id: number }
        Returns: Json
      }
      staff_get_or_create_shop_cart: {
        Args: { p_customer_group_id: number; p_shop_id: number }
        Returns: Json
      }
      staff_mark_pbc_packed: { Args: { p_file_id: number }; Returns: Json }
      staff_price_shop_order: {
        Args: {
          p_cargo_rate?: number
          p_fx_rate?: number
          p_items: Json
          p_order_id: number
          p_profit_basis?: string
          p_profit_pct?: number
        }
        Returns: Json
      }
      staff_remove_shop_cart_item: {
        Args: { p_cart_item_id: number }
        Returns: Json
      }
      staff_set_catalog_delivered_qty: {
        Args: { p_items?: Json; p_order_id: number }
        Returns: Json
      }
      staff_set_catalog_ordered_qty: {
        Args: { p_items: Json; p_order_id: number }
        Returns: Json
      }
      staff_shop_cart_response_json: {
        Args: { p_cart_id: number }
        Returns: Json
      }
      staff_start_catalog_procurement: {
        Args: { p_order_id: number }
        Returns: Json
      }
      staff_submit_dropship_order_from_cart: {
        Args: {
          p_cod_charge_amount?: number
          p_customer_group_id: number
          p_delivery_charge_amount?: number
          p_delivery_instructions?: string
          p_discount_amount?: number
          p_is_prepaid?: boolean
          p_packing_charge_amount?: number
          p_print_charge_amount?: number
          p_profile_id?: number
          p_recipient_name: string
          p_recipient_pays_cod?: boolean
          p_recipient_pays_delivery?: boolean
          p_recipient_phone: string
          p_recipient_phone_secondary?: string
          p_shipping_address: string
          p_shipping_district?: string
          p_shipping_post_code?: string
          p_shipping_thana?: string
          p_shop_id: number
        }
        Returns: Json
      }
      staff_update_shop_cart_item_price: {
        Args: { p_cart_item_id: number; p_price: number }
        Returns: Json
      }
      staff_update_shop_cart_item_qty: {
        Args: { p_cart_item_id: number; p_quantity: number }
        Returns: Json
      }
      stamp_bill_kernel_fields: {
        Args: { p_bill_id: number }
        Returns: undefined
      }
      stamp_global_shipment_landed_costs: {
        Args: { p_shipment_id: number }
        Returns: number
      }
      stock_grade_tag_id_for_slug: { Args: { p_slug: string }; Returns: number }
      stock_location_matches_filter: {
        Args: { p_filter_id: number; p_location_id: number }
        Returns: boolean
      }
      submit_dropship_order_from_cart: {
        Args: {
          p_cod_charge_amount?: number
          p_delivery_charge_amount?: number
          p_delivery_instructions?: string
          p_discount_amount?: number
          p_is_prepaid?: boolean
          p_packing_charge_amount?: number
          p_print_charge_amount?: number
          p_profile_id?: number
          p_recipient_name: string
          p_recipient_pays_cod?: boolean
          p_recipient_pays_delivery?: boolean
          p_recipient_phone: string
          p_recipient_phone_secondary?: string
          p_shipping_address: string
          p_shipping_district?: string
          p_shipping_post_code?: string
          p_shipping_thana?: string
          p_shop_id: number
        }
        Returns: Json
      }
      submit_shop_cart_item_resell_discount_request: {
        Args: {
          p_cart_item_id: number
          p_reason: string
          p_requested_price: number
        }
        Returns: Json
      }
      submit_shop_order_from_cart: {
        Args: {
          p_cart_id: number
          p_cod_charge_amount?: number
          p_delivery_charge_amount?: number
          p_delivery_instructions?: string
          p_discount_amount?: number
          p_is_prepaid?: boolean
          p_packing_charge_amount?: number
          p_print_charge_amount?: number
          p_profile_id?: number
          p_recipient_name: string
          p_recipient_phone: string
          p_recipient_phone_secondary?: string
          p_shipping_address: string
          p_shipping_district?: string
          p_shipping_thana?: string
        }
        Returns: Json
      }
      submit_stock_physical_count: {
        Args: { p_count_id: number }
        Returns: Json
      }
      sum_preorder_stock_picks: {
        Args: { p_stock_picks: Json }
        Returns: number
      }
      sum_preorder_vendor_placements: {
        Args: { p_placements: Json }
        Returns: number
      }
      sync_dropship_draft_bills_after_settlement: {
        Args: { p_order_id: number }
        Returns: Json
      }
      sync_dropship_tenant_b2b_invoice_from_order: {
        Args: { p_order_id: number }
        Returns: Json
      }
      sync_investor_profile_membership: {
        Args: {
          p_email: string
          p_investor_id: number
          p_is_active: boolean
          p_tenant_id: number
        }
        Returns: undefined
      }
      sync_invoice_from_preorder_demand_document: {
        Args: {
          p_document_id: number
          p_document_type: string
          p_tenant_id: number
        }
        Returns: Json
      }
      sync_pp_ap_bill_draft_from_order: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      sync_pp_bundle_boxes_to_billed: {
        Args: { p_bundle_id: number; p_tenant_id: number }
        Returns: Json
      }
      sync_sales_invoice_charges_from_header: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      sync_shipment_ap_bills: { Args: { p_shipment_id: number }; Returns: Json }
      thrift_barcode_sequence_sort_key: {
        Args: { p_barcode_id: string }
        Returns: {
          sort_prefix: string
          sort_seq: number
          sort_year: string
        }[]
      }
      transfer_dropship_reseller_profit: {
        Args: { p_order_id: number; p_payload?: Json; p_tenant_id: number }
        Returns: Json
      }
      transfer_network_owner: {
        Args: { p_new_email: string; p_tenant_id: number }
        Returns: Json
      }
      transfer_wallet_balance: {
        Args: {
          p_amount: number
          p_currency_code?: string
          p_entity_id: number
          p_entity_type: string
          p_from_bucket: string
          p_metadata?: Json
          p_notes?: string
          p_tenant_id: number
          p_to_bucket: string
        }
        Returns: Json
      }
      try_normalize_e164_phone: {
        Args: { p_default_country_code?: string; p_phone: string }
        Returns: string
      }
      unarchive_shipment: {
        Args: { p_id: number }
        Returns: {
          archived_at: string | null
          assigned_child_tenant_id: number | null
          buckets: NonNullable<Json>
          cargo_company_id: number | null
          cargo_invoice_total: number | null
          closed_at: string | null
          costs_locked: boolean
          costs_locked_at: string | null
          costs_locked_by: string | null
          created_at: string
          flight_boarded_date: string | null
          id: number
          inventory_added: boolean
          is_archived: boolean
          is_closed: boolean
          name: string
          progress_flow_id: number | null
          progress_tag_id: number | null
          public_tracking_token: string | null
          purchase_invoice_total: number | null
          received_date: string | null
          received_weight: number | null
          shipment_cost_currency_id: number | null
          shipment_purchase_currency_id: number | null
          status: string
          stock_ready: boolean
          tenant_id: number
          tenant_shipment_id: number | null
          total_weight_kg: number | null
          type: Database["public"]["Enums"]["global_shipment_type"]
          updated_at: string
          vendor_id: number | null
        }
        SetofOptions: {
          from: "*"
          to: "global_shipments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      unpost_global_invoice: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      unpost_sales_invoice: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      unreceive_pp_origin_parcel: {
        Args: {
          p_parcel_id: number
          p_purchase_batch_id?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      update_catalog_order_item_for_staff: {
        Args: {
          p_item_id: number
          p_order_id: number
          p_payload: Json
          p_tenant_id: number
        }
        Returns: Json
      }
      update_catalog_order_rates_for_staff: {
        Args: { p_order_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      update_costing_file: {
        Args: {
          p_customer_group_id?: number
          p_id: number
          p_market?: string
          p_name?: string
        }
        Returns: {
          admin_profit_rate: number
          cargo_rate_1kg: number
          cargo_rate_2kg: number
          conversion_rate: number
          created_at: string
          created_by_email: string
          customer_group_id: number
          default_shipment_id: number
          id: number
          market: string
          name: string
          status: Database["public"]["Enums"]["costing_file_status"]
          tenant_id: number
          updated_at: string
        }[]
      }
      update_costing_file_item_customer_profit: {
        Args: { p_customer_profit_rate: number; p_id: number }
        Returns: {
          customer_profit_rate: number
          id: number
          updated_at: string
        }[]
      }
      update_costing_file_item_enrichment:
        | {
            Args: {
              p_delivery_price_gbp?: number
              p_id: number
              p_image_url?: string
              p_name?: string
              p_package_weight?: number
              p_price_in_web_gbp?: number
              p_product_weight?: number
            }
            Returns: {
              costing_file_id: number
              delivery_price_gbp: number
              id: number
              image_url: string
              name: string
              package_weight: number
              price_in_web_gbp: number
              product_weight: number
              updated_at: string
            }[]
          }
        | {
            Args: {
              p_delivery_price_gbp: number
              p_id: number
              p_image_url: string
              p_item_type: string
              p_name: string
              p_package_weight: number
              p_price_in_web_gbp: number
              p_product_weight: number
            }
            Returns: {
              assigned_shipment_id: number
              auxiliary_price_gbp: number
              cargo_rate: number
              costing_file_id: number
              costing_price_bdt: number
              costing_price_gbp: number
              created_at: string
              created_by_email: string
              customer_profit_rate: number
              delivery_price_gbp: number
              id: number
              image_url: string
              item_price_gbp: number
              name: string
              offer_price_bdt: number
              package_weight: number
              price_in_web_gbp: number
              product_weight: number
              quantity: number
              status: Database["public"]["Enums"]["costing_file_item_status"]
              updated_at: string
              website_url: string
            }[]
          }
      update_costing_file_item_offer: {
        Args: {
          p_auxiliary_price_gbp?: number
          p_cargo_rate?: number
          p_costing_price_bdt?: number
          p_costing_price_gbp?: number
          p_id: number
          p_item_price_gbp?: number
          p_offer_price_override_bdt?: number
        }
        Returns: {
          auxiliary_price_gbp: number
          cargo_rate: number
          costing_price_bdt: number
          costing_price_gbp: number
          id: number
          item_price_gbp: number
          offer_price_bdt: number
          offer_price_override_bdt: number
          updated_at: string
        }[]
      }
      update_costing_file_item_status: {
        Args: {
          p_id: number
          p_status: Database["public"]["Enums"]["costing_file_item_status"]
        }
        Returns: {
          id: number
          status: Database["public"]["Enums"]["costing_file_item_status"]
          updated_at: string
        }[]
      }
      update_costing_file_items_customer_profit: {
        Args: { p_costing_file_id: number; p_customer_profit_rate: number }
        Returns: {
          customer_profit_rate: number
          id: number
          updated_at: string
        }[]
      }
      update_costing_file_pricing: {
        Args: {
          p_admin_profit_rate?: number
          p_cargo_rate_1kg?: number
          p_cargo_rate_2kg?: number
          p_conversion_rate?: number
          p_id: number
        }
        Returns: {
          admin_profit_rate: number
          cargo_rate_1kg: number
          cargo_rate_2kg: number
          conversion_rate: number
          id: number
          updated_at: string
        }[]
      }
      update_costing_file_status: {
        Args: {
          p_id: number
          p_status: Database["public"]["Enums"]["costing_file_status"]
        }
        Returns: {
          id: number
          status: Database["public"]["Enums"]["costing_file_status"]
          updated_at: string
        }[]
      }
      update_customer_account_for_staff: {
        Args: {
          p_accent_color?: string
          p_address?: string
          p_admin_name?: string
          p_customer_group_id: number
          p_email?: string
          p_group_name: string
          p_is_active?: boolean
          p_phone?: string
          p_phone_country_code?: string
          p_profile_id?: number
          p_tenant_id: number
        }
        Returns: undefined
      }
      update_customer_group_member_for_staff: {
        Args: {
          p_clear_tenant_role_id?: boolean
          p_customer_group_id: number
          p_email?: string
          p_is_active?: boolean
          p_member_id: number
          p_name?: string
          p_role?: Database["public"]["Enums"]["customer_group_role"]
          p_tenant_id: number
          p_tenant_role_id?: number
        }
        Returns: Json
      }
      update_draft_bill: {
        Args: { p_bill_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      update_dropship_consignment: {
        Args: {
          p_allow_open_box?: boolean
          p_cod_charge_amount?: number
          p_cod_collect_amount?: number
          p_courier_awb_number?: string
          p_courier_consignment_id?: string
          p_courier_cost_amount?: number
          p_courier_order_ref?: string
          p_courier_service_id?: string
          p_courier_tracking_number?: string
          p_delivery_charge_amount?: number
          p_delivery_instruction_notes?: string
          p_delivery_zone?: string
          p_item_category?: string
          p_order_id: number
          p_package_weight_band?: string
          p_parcel_description?: string
          p_payout_account_info?: string
          p_payout_account_type?: string
          p_pickup_address?: string
          p_pickup_phone?: string
          p_recipient_name?: string
          p_recipient_phone?: string
          p_recipient_phone_secondary?: string
          p_sender_name?: string
          p_shipping_address?: string
          p_shipping_district?: string
          p_shipping_thana?: string
          p_tracking_url?: string
        }
        Returns: Json
      }
      update_dropship_order_gift_item_cost: {
        Args: {
          p_gift_cost_amount: number
          p_gift_cost_charged_to: string
          p_order_item_id: number
        }
        Returns: Json
      }
      update_global_invoice_header: {
        Args: {
          p_cod_charge?: number
          p_discount_amount?: number
          p_invoice_date?: string
          p_invoice_id: number
          p_invoice_no?: string
          p_note?: string
          p_print_charge?: number
          p_recipient_address?: string
          p_recipient_name?: string
          p_recipient_phone?: string
          p_shipping_charge?: number
          p_wrapping_charge?: number
        }
        Returns: undefined
      }
      update_global_shipment_item: {
        Args: { p_item_id: number; p_patch: Json }
        Returns: Json
      }
      update_global_shipment_items_order: {
        Args: { p_items: Json }
        Returns: undefined
      }
      update_membership_name: {
        Args: { p_membership_id: number; p_name: string }
        Returns: {
          accent_color: string | null
          created_at: string
          email: string
          id: number
          investor_id: number | null
          is_active: boolean
          name: string | null
          preference: NonNullable<Json>
          role: Database["public"]["Enums"]["app_role"]
          tenant_id: number | null
          tenant_role_id: number | null
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "memberships"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      update_membership_preference_for_self: {
        Args: { p_membership_id: number; p_preference: Json }
        Returns: {
          created_at: string
          email: string
          id: number
          is_active: boolean
          preference: Json
          role: Database["public"]["Enums"]["app_role"]
          tenant_id: number
          updated_at: string
        }[]
      }
      update_payment_instrument_details: {
        Args: {
          p_bd_bank_id?: number
          p_cheque_date?: string
          p_cheque_number?: string
          p_instrument_id: number
          p_reference?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      update_pp_ap_bill_draft: {
        Args: {
          p_bill_id: number
          p_currency_code: string
          p_invoice_date?: string
          p_line_ids: number[]
          p_note?: string
          p_other_fee?: number
          p_quantities?: Json
          p_request_nonce?: string
          p_shipping_fee?: number
          p_tax_fee?: number
          p_tenant_id: number
          p_web_purchase_prices?: Json
        }
        Returns: Json
      }
      update_pp_ar_bill_draft: {
        Args: {
          p_ap_fee_allocations?: Json
          p_apply_profit_on_fees?: boolean
          p_bill_id: number
          p_books_exchange_rate: number
          p_invoice_date?: string
          p_line_ids: number[]
          p_note?: string
          p_other_fee?: number
          p_profit_pct: number
          p_quantities?: Json
          p_request_nonce?: string
          p_shipping_fee?: number
          p_tax_fee?: number
          p_tenant_id: number
        }
        Returns: Json
      }
      update_pp_ar_cargo_bill_draft: {
        Args: {
          p_bill_id: number
          p_books_exchange_rate: number
          p_cargo_rate_per_kg: number
          p_invoice_date?: string
          p_note?: string
          p_tenant_id: number
          p_txn_currency_code: string
          p_weight_kg: number
        }
        Returns: Json
      }
      update_pp_cargo_bill_draft: {
        Args: {
          p_amount: number
          p_cargo_invoice_no?: string
          p_currency_code: string
          p_invoice_date?: string
          p_note?: string
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      update_pp_order_line: {
        Args: {
          p_description?: string
          p_line_id: number
          p_needed_qty: number
          p_request_id: number
          p_tenant_id: number
          p_url: string
        }
        Returns: Json
      }
      update_pp_order_line_staff: {
        Args: {
          p_cart_qty?: number
          p_currency_code?: string
          p_delivered_qty?: number
          p_description?: string
          p_image_url?: string
          p_in_flight_qty?: number
          p_is_added_to_cart?: boolean
          p_line_id: number
          p_local_damaged_qty?: number
          p_local_lost_qty?: number
          p_local_warehouse_qty?: number
          p_needed_qty?: number
          p_origin_order_number?: string
          p_patch_fields?: string[]
          p_placed_qty?: number
          p_placement_status?: string
          p_pp_supplier_group_id?: number
          p_product_name?: string
          p_tenant_id: number
          p_tracking_id?: string
          p_tracking_ids?: string[]
          p_tracking_url?: string
          p_tracking_urls?: string[]
          p_unit_price?: number
          p_url?: string
        }
        Returns: Json
      }
      update_pp_order_line_supplier: {
        Args: {
          p_line_id: number
          p_origin_order_number?: string
          p_payment_ref?: string
          p_people_group_member_id: number
          p_placed_qty?: number
          p_placement_status?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      update_pp_people_group_profit_rate: {
        Args: {
          p_people_group_id: number
          p_profit_rate: number
          p_tenant_id: number
        }
        Returns: Json
      }
      update_pp_purchase_batch_trackers: {
        Args: {
          p_batch_id: number
          p_people_group_member_id?: number
          p_tenant_id: number
          p_tracking_ids?: string[]
          p_tracking_urls?: string[]
        }
        Returns: Json
      }
      update_pp_purchase_request_instructions: {
        Args: {
          p_bucket_instructions: Json
          p_request_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      update_pp_shipment: {
        Args: {
          p_clear_cargo_group?: boolean
          p_name?: string
          p_pp_cargo_group_id?: number
          p_shipment_id: number
          p_status?: string
          p_tenant_id: number
          p_total_weight_kg?: number
        }
        Returns: Json
      }
      update_pp_uk_complaint_return: {
        Args: {
          p_comment?: string
          p_complaint_id: number
          p_return_status?: string
          p_return_tracking_number?: string
          p_tenant_id: number
        }
        Returns: Json
      }
      update_product_based_costing_items: {
        Args: { p_items: Json }
        Returns: {
          assigned_shipment_id: number | null
          barcode: string | null
          brand: string | null
          confirmed_quantity: number | null
          created_at: string
          id: number
          image_url: string | null
          input_type: string | null
          is_offer_price_manual: boolean
          market_code: string | null
          name: string | null
          net_price_gbp: number | null
          note: string | null
          offer_price: number | null
          package_weight: number | null
          price_gbp: number | null
          product_based_costing_file_id: number | null
          product_code: string | null
          product_id: number | null
          product_weight: number | null
          quantity: number | null
          sort_order: number
          updated_at: string
          vendor_code: string | null
          vendor_id: number | null
          web_link: string | null
        }[]
        SetofOptions: {
          from: "*"
          to: "product_based_costing_items"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      update_product_based_costing_items_order: {
        Args: { p_items: Json }
        Returns: undefined
      }
      update_sales_invoice_from_payload: {
        Args: { p_invoice_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      update_shipment: {
        Args: { p_field: string; p_id: number; p_value: string }
        Returns: {
          cargo_conversion_rate: number | null
          cargo_rate: number | null
          created_at: string
          id: number
          inventory_added: boolean
          market_code: string | null
          name: string
          product_conversion_rate: number | null
          received_weight: number | null
          shipment_type: string
          status: string
          tenant_id: number
          tenant_shipment_id: number
          transaction_rate: number | null
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "shipments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      update_shipment_ap_bill_v2: {
        Args: { p_bill_id: number; p_payload: Json; p_shipment_id: number }
        Returns: Json
      }
      update_shipment_investment_cost_share: {
        Args: { p_cost_share_pct: number; p_shipment_investment_id: number }
        Returns: {
          actual_profit: number
          allocated_cost: number
          computed_profit: number
          cost_share_pct: number | null
          created_at: string
          global_shipment_id: number
          id: number
          invested_amount: number
          investor_id: number
          profit_status: string
          status: Database["public"]["Enums"]["shipment_investment_status"]
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "shipment_investments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      update_shipment_progress_flow: {
        Args: { p_flow_id: number; p_name?: string }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          name: string
          slug: string
          tenant_id: number
        }
        SetofOptions: {
          from: "*"
          to: "shipment_progress_flows"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      update_shipment_progress_flow_stage: {
        Args: { p_color?: string; p_flow_stage_id: number; p_name?: string }
        Returns: {
          color: string
          flow_id: number
          flow_stage_id: number
          is_active: boolean
          name: string
          slug: string
          sort_order: number
          tag_id: number
        }[]
      }
      update_shipment_progress_tag: {
        Args: {
          p_color?: string
          p_name?: string
          p_sort_order?: number
          p_tag_id: number
        }
        Returns: {
          category_id: number | null
          color: string
          created_at: string
          created_by_email: string
          group_name: string | null
          id: number
          is_active: boolean
          is_system: boolean
          metadata: NonNullable<Json>
          name: string
          slug: string
          sort_order: number | null
          tenant_id: number | null
          type: string
        }
        SetofOptions: {
          from: "*"
          to: "tags"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      update_shipment_report_dates: {
        Args: {
          p_bill_dates?: Json
          p_closed_at?: string
          p_flight_boarded_date?: string
          p_received_date?: string
          p_shipment_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      update_shop_cart_charges: {
        Args: {
          p_charges: Json
          p_expected_cart_id?: number
          p_shop_id: number
        }
        Returns: Json
      }
      update_shop_cart_delivery_details: {
        Args: { p_delivery_details: Json; p_shop_id: number }
        Returns: Json
      }
      update_shop_cart_item_price: {
        Args: { p_cart_item_id: number; p_price: number }
        Returns: Json
      }
      update_shop_cart_item_qty: {
        Args: { p_cart_item_id: number; p_quantity: number }
        Returns: Json
      }
      update_shop_order_charges_for_staff: {
        Args: { p_order_id: number; p_payload: Json; p_tenant_id: number }
        Returns: Json
      }
      update_shop_order_hidden_from_customer_for_staff: {
        Args: {
          p_hidden_from_customer: boolean
          p_order_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      update_shop_order_status_for_staff: {
        Args: { p_order_id: number; p_status: string; p_tenant_id: number }
        Returns: Json
      }
      update_task: {
        Args: {
          p_assigned_user_ids?: string[]
          p_clear_description?: boolean
          p_clear_due_date?: boolean
          p_clear_project_slug?: boolean
          p_description?: string
          p_due_date?: string
          p_entry_type?: string
          p_priority?: string
          p_project_slug?: string
          p_status?: string
          p_task_id: number
          p_tenant_id: number
          p_title?: string
        }
        Returns: Json
      }
      update_task_project: {
        Args: {
          p_name: string
          p_project_id: number
          p_slug: string
          p_tenant_id: number
        }
        Returns: Json
      }
      update_tenant_for_superadmin: {
        Args: {
          p_is_active: boolean
          p_name: string
          p_parent_id?: number
          p_public_domain?: string
          p_slug: string
          p_tenant_id: number
        }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number
          preference: Json
          public_domain: string
          slug: string
          updated_at: string
        }[]
      }
      update_tenant_module_for_superadmin: {
        Args: {
          p_id: number
          p_is_active?: boolean
          p_module_key?: string
          p_tenant_id?: number
        }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          module_key: string
          tenant_id: number
          updated_at: string
        }[]
      }
      update_tenant_preference_for_admin: {
        Args: { p_preference: Json; p_tenant_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          name: string
          parent_id: number
          preference: Json
          public_domain: string
          slug: string
          updated_at: string
        }[]
      }
      update_tenant_role: {
        Args: { p_is_admin: boolean; p_name: string; p_role_id: number }
        Returns: {
          created_at: string
          id: number
          is_active: boolean
          is_admin: boolean
          is_system: boolean
          name: string
          scope: string
          slug: string
          source_app_role: Database["public"]["Enums"]["app_role"] | null
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "tenant_roles"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      update_thrift_sales_delivery_status: {
        Args: {
          p_actor?: string
          p_delivery_status: string
          p_invoice_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      upsert_customer_group_member_grant: {
        Args: {
          p_action: string
          p_cgm_id: number
          p_effect: string
          p_module_key: string
        }
        Returns: {
          action: string
          created_at: string
          customer_group_member_id: number
          effect: string
          id: number
          module_key: string
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "customer_group_member_grants"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      upsert_customer_group_shop_profile: {
        Args: {
          p_customer_group_id: number
          p_default_can_add_to_cart: boolean
          p_default_can_browse: boolean
          p_default_can_negotiate: boolean
          p_default_can_place_order: boolean
          p_default_can_see_buy_price: boolean
          p_default_can_see_sell_price: boolean
          p_default_can_set_dropship_price: boolean
          p_default_can_view_quantity: boolean
          p_is_active: boolean
          p_tenant_id: number
        }
        Returns: {
          created_at: string
          customer_group_id: number
          default_can_add_to_cart: boolean
          default_can_browse: boolean
          default_can_negotiate: boolean
          default_can_place_order: boolean
          default_can_see_buy_price: boolean
          default_can_see_resell_minimum_price: boolean
          default_can_see_sell_price: boolean
          default_can_set_dropship_price: boolean
          default_can_view_quantity: boolean
          id: number
          is_active: boolean
          tenant_id: number
          updated_at: string
        }[]
        SetofOptions: {
          from: "*"
          to: "customer_group_shop_profiles"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      upsert_draft_bill: {
        Args: { p_payload: Json }
        Returns: {
          ap_kind: string | null
          ap_shipment_id: number | null
          books_exchange_rate: number | null
          channel_meta: Json | null
          charges_amount: number | null
          collection_source:
            | Database["public"]["Enums"]["collection_source_type"]
            | null
          created_at: string | null
          created_by: string | null
          currency_code: string | null
          discount_amount: number | null
          document_kind:
            | Database["public"]["Enums"]["bill_document_kind"]
            | null
          due_amount: number | null
          due_date: string | null
          from_profile_id: number | null
          id: number | null
          invoice_date: string | null
          invoice_no: string | null
          invoice_status:
            | Database["public"]["Enums"]["global_invoice_status"]
            | null
          invoice_type:
            | Database["public"]["Enums"]["global_invoice_type"]
            | null
          issued_by_tenant_id: number | null
          note: string | null
          paid_amount: number | null
          parent_bill_id: number | null
          payment_status: string | null
          print_charge: number | null
          profile_id: number | null
          recipient_address: string | null
          recipient_name: string | null
          recipient_phone: string | null
          recipient_profile_id: number | null
          retail_billing_mode:
            | Database["public"]["Enums"]["retail_billing_mode"]
            | null
          settlement_kind:
            | Database["public"]["Enums"]["bill_settlement_kind"]
            | null
          shipping_charge: number | null
          shop_order_id: number | null
          source_id: string | null
          source_key: string | null
          source_type: string | null
          subtotal_amount: number | null
          tenant_id: number | null
          to_profile_id: number | null
          total_amount: number | null
          txn_currency_code: string | null
          txn_total_amount: number | null
          updated_at: string | null
          wrapping_charge: number | null
          written_off_amount: number | null
        }
        SetofOptions: {
          from: "*"
          to: "bills"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      upsert_dropship_courier_ap_bill: {
        Args: { p_keep_as_draft?: boolean; p_order_id: number }
        Returns: Json
      }
      upsert_dropship_courier_ar_bill: {
        Args: { p_keep_as_draft?: boolean; p_order_id: number }
        Returns: Json
      }
      upsert_global_stock_allocation: {
        Args: {
          p_child_tenant_id: number
          p_quantity: number
          p_stock_id: number
          p_tenant_id: number
        }
        Returns: Json
      }
      upsert_investor_profile: {
        Args: {
          p_address: string
          p_currency_code: string
          p_email: string
          p_id: number
          p_is_active: boolean
          p_name: string
          p_notes: string
          p_phone: string
          p_tenant_id: number
        }
        Returns: {
          address: string | null
          created_at: string
          currency_code: string
          email: string | null
          id: number
          is_active: boolean
          name: string
          notes: string | null
          phone: string | null
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "investors"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      upsert_membership_grant: {
        Args: {
          p_action: string
          p_effect: string
          p_membership_id: number
          p_module_key: string
        }
        Returns: {
          action: string
          created_at: string
          created_by_email: string | null
          effect: string
          id: number
          membership_id: number
          module_key: string
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "membership_grants"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      upsert_my_notification_preferences: {
        Args: { p_channel_push: boolean }
        Returns: Json
      }
      upsert_pbc_backlog_from_item: {
        Args: { p_costing_item_id: number }
        Returns: {
          barcode: string | null
          created_at: string
          id: number
          image_url: string | null
          last_costing_file_id: number | null
          last_costing_item_id: number | null
          name: string
          note: string | null
          open_quantity: number
          package_weight: number | null
          price_gbp: number | null
          product_code: string | null
          product_id: number
          product_weight: number | null
          profile_id: number
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "product_based_costing_backlog_items"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      upsert_pp_batch_parcel: {
        Args: {
          p_allocated_qty?: number
          p_batch_id: number
          p_dispatched_at?: string
          p_estimated_arrival_at?: string
          p_parcel_id?: number
          p_people_group_member_id?: number
          p_tenant_id: number
          p_tracking_number: string
          p_tracking_url?: string
        }
        Returns: Json
      }
      upsert_pp_order_line_purchase_batch: {
        Args: {
          p_batch_id?: number
          p_order_line_id: number
          p_order_url?: string
          p_origin_order_number: string
          p_payment_ref?: string
          p_people_group_member_id?: number
          p_placed_qty: number
          p_tenant_id: number
          p_web_purchase_price?: number
        }
        Returns: Json
      }
      upsert_preorder_demand:
        | {
            Args: {
              p_notes?: string
              p_placed_quantity?: number
              p_source_id: number
              p_source_type: Database["public"]["Enums"]["preorder_demand_source_type"]
              p_stock_picks?: Json
              p_tenant_id: number
              p_vendor_id?: number
            }
            Returns: {
              confirmed_quantity: number
              created_at: string
              delivered_quantity: number
              id: number
              notes: string | null
              open_quantity: number
              placed_quantity: number
              profile_id: number | null
              source_id: number
              source_type: Database["public"]["Enums"]["preorder_demand_source_type"]
              stock_picks: NonNullable<Json>
              tenant_id: number
              updated_at: string
              updated_by_user_id: string | null
              vendor_id: number | null
              vendor_placements: NonNullable<Json>
            }
            SetofOptions: {
              from: "*"
              to: "preorder_demand"
              isOneToOne: true
              isSetofReturn: false
            }
          }
        | {
            Args: {
              p_notes?: string
              p_placed_quantity?: number
              p_source_id: number
              p_source_type: Database["public"]["Enums"]["preorder_demand_source_type"]
              p_stock_picks?: Json
              p_tenant_id: number
              p_vendor_id?: number
              p_vendor_placements?: Json
            }
            Returns: {
              confirmed_quantity: number
              created_at: string
              delivered_quantity: number
              id: number
              notes: string | null
              open_quantity: number
              placed_quantity: number
              profile_id: number | null
              source_id: number
              source_type: Database["public"]["Enums"]["preorder_demand_source_type"]
              stock_picks: NonNullable<Json>
              tenant_id: number
              updated_at: string
              updated_by_user_id: string | null
              vendor_id: number | null
              vendor_placements: NonNullable<Json>
            }
            SetofOptions: {
              from: "*"
              to: "preorder_demand"
              isOneToOne: true
              isSetofReturn: false
            }
          }
      upsert_profile_for_party: {
        Args: {
          p_accent_color?: string
          p_address?: string
          p_deleted_at?: string
          p_email?: string
          p_is_active?: boolean
          p_is_phone_unique?: boolean
          p_name: string
          p_phone?: string
          p_phone_country_code?: string
          p_profile_type: Database["public"]["Enums"]["profile_party_type"]
          p_subject_id: number
          p_tenant_id: number
        }
        Returns: number
      }
      upsert_recipient_profile_and_address: {
        Args: {
          p_address?: string
          p_district?: string
          p_name: string
          p_phone: string
          p_phone_secondary?: string
          p_tenant_id: number
          p_thana?: string
        }
        Returns: Json
      }
      upsert_recipient_profile_by_phone: {
        Args: {
          p_address?: string
          p_district?: string
          p_name: string
          p_phone: string
          p_secondary_phone?: string
          p_tenant_id: number
          p_thana?: string
        }
        Returns: Json
      }
      upsert_shipment_investment: {
        Args: {
          p_cost_share_pct: number
          p_global_shipment_id: number
          p_id: number
          p_investor_id: number
          p_tenant_id: number
        }
        Returns: {
          actual_profit: number
          allocated_cost: number
          computed_profit: number
          cost_share_pct: number | null
          created_at: string
          global_shipment_id: number
          id: number
          invested_amount: number
          investor_id: number
          profit_status: string
          status: Database["public"]["Enums"]["shipment_investment_status"]
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "shipment_investments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      upsert_shop:
        | {
            Args: {
              p_allow_delivery?: boolean
              p_buy_currency_id?: number
              p_deduct_charges_from_margin?: boolean
              p_deduct_cod_from_margin?: boolean
              p_deduct_delivery_from_margin?: boolean
              p_deduct_packing_from_margin?: boolean
              p_deduct_print_from_margin?: boolean
              p_default_cod_charge_pct?: number
              p_default_currency_id?: number
              p_default_delivery_charge_amount?: number
              p_default_packing_charge_amount?: number
              p_default_print_charge_amount?: number
              p_global_stock_type_id?: number
              p_id?: number
              p_is_active: boolean
              p_is_negotiable: boolean
              p_markup_percentage?: number
              p_name: string
              p_order_mode: Database["public"]["Enums"]["shop_order_mode_enum"]
              p_pricing_method?: string
              p_quantity_display_mode?: string
              p_sell_currency_id?: number
              p_shop_type?: Database["public"]["Enums"]["shop_type_enum"]
              p_show_stock_quantity: boolean
              p_slug: string
              p_tenant_id: number
              p_vendor_code?: string
              p_vendor_filters?: Json
            }
            Returns: {
              allow_delivery: boolean
              buy_currency_id: number
              category_ids: number[] | null
              created_at: string
              deduct_charges_from_margin: boolean
              deduct_cod_from_margin: boolean
              deduct_delivery_from_margin: boolean
              deduct_packing_from_margin: boolean
              deduct_print_from_margin: boolean
              deduct_return_charge_from_middle_man: boolean | null
              default_currency_id: number | null
              default_packing_charge_amount: number
              default_print_charge_amount: number
              deleted_at: string | null
              deleted_by: string | null
              description: string | null
              display_quantity_add: number
              global_stock_type_id: number | null
              id: number
              is_active: boolean
              is_negotiable: boolean
              markup_percentage: number
              min_available_units: number
              name: string
              order_mode: Database["public"]["Enums"]["shop_order_mode_enum"]
              pricing_method: string
              quantity_display_mode: string
              sell_currency_id: number
              shop_type: Database["public"]["Enums"]["shop_type_enum"]
              show_stock_quantity: boolean
              slug: string
              tenant_id: number
              updated_at: string
              vendor_code: string | null
              vendor_filters: Json | null
            }[]
            SetofOptions: {
              from: "*"
              to: "shops"
              isOneToOne: false
              isSetofReturn: true
            }
          }
        | {
            Args: {
              p_allow_delivery?: boolean
              p_buy_currency_id?: number
              p_category_ids?: number[]
              p_deduct_charges_from_margin?: boolean
              p_deduct_packing_from_margin?: boolean
              p_deduct_print_from_margin?: boolean
              p_default_currency_id?: number
              p_default_packing_charge_amount?: number
              p_default_print_charge_amount?: number
              p_description?: string
              p_display_quantity_add?: number
              p_global_stock_type_id?: number
              p_id?: number
              p_is_active: boolean
              p_is_negotiable: boolean
              p_markup_percentage?: number
              p_min_available_units?: number
              p_name: string
              p_order_mode: Database["public"]["Enums"]["shop_order_mode_enum"]
              p_pricing_method?: string
              p_quantity_display_mode?: string
              p_sell_currency_id?: number
              p_shop_type?: Database["public"]["Enums"]["shop_type_enum"]
              p_show_stock_quantity: boolean
              p_slug: string
              p_tenant_id: number
              p_vendor_code?: string
              p_vendor_filters?: Json
            }
            Returns: {
              allow_delivery: boolean
              buy_currency_id: number
              category_ids: number[] | null
              created_at: string
              deduct_charges_from_margin: boolean
              deduct_cod_from_margin: boolean
              deduct_delivery_from_margin: boolean
              deduct_packing_from_margin: boolean
              deduct_print_from_margin: boolean
              deduct_return_charge_from_middle_man: boolean | null
              default_currency_id: number | null
              default_packing_charge_amount: number
              default_print_charge_amount: number
              deleted_at: string | null
              deleted_by: string | null
              description: string | null
              display_quantity_add: number
              global_stock_type_id: number | null
              id: number
              is_active: boolean
              is_negotiable: boolean
              markup_percentage: number
              min_available_units: number
              name: string
              order_mode: Database["public"]["Enums"]["shop_order_mode_enum"]
              pricing_method: string
              quantity_display_mode: string
              sell_currency_id: number
              shop_type: Database["public"]["Enums"]["shop_type_enum"]
              show_stock_quantity: boolean
              slug: string
              tenant_id: number
              updated_at: string
              vendor_code: string | null
              vendor_filters: Json | null
            }[]
            SetofOptions: {
              from: "*"
              to: "shops"
              isOneToOne: false
              isSetofReturn: true
            }
          }
      upsert_shop_auto_gift_item: {
        Args: { p_payload: Json; p_shop_id: number }
        Returns: Json
      }
      upsert_shop_customer_group_access: {
        Args: {
          p_can_add_to_cart?: boolean
          p_can_browse?: boolean
          p_can_negotiate?: boolean
          p_can_place_order?: boolean
          p_can_see_buy_price?: boolean
          p_can_see_resell_minimum_price?: boolean
          p_can_see_sell_price?: boolean
          p_can_set_dropship_price?: boolean
          p_can_view_quantity?: boolean
          p_credit_limit_amount?: number
          p_credit_limit_currency_id?: number
          p_customer_group_id: number
          p_price_tier_code?: string
          p_shop_id: number
          p_status: boolean
        }
        Returns: {
          can_add_to_cart: boolean | null
          can_browse: boolean | null
          can_negotiate: boolean | null
          can_place_order: boolean | null
          can_see_buy_price: boolean | null
          can_see_resell_minimum_price: boolean | null
          can_see_sell_price: boolean | null
          can_set_dropship_price: boolean | null
          can_view_quantity: boolean | null
          created_at: string
          credit_limit_amount: number | null
          credit_limit_currency_id: number | null
          customer_group_id: number
          id: number
          price_tier_code: string | null
          shop_id: number
          status: boolean
          updated_at: string
        }[]
        SetofOptions: {
          from: "*"
          to: "shop_customer_group_access"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      upsert_shop_pricing_rule:
        | {
            Args: {
              p_is_auto_publish: boolean
              p_markup_percentage: number
              p_shop_id: number
            }
            Returns: {
              created_at: string
              default_add_quantity: number
              default_show_quantity: boolean
              dropship_markup_percentage: number
              id: number
              is_auto_publish: boolean
              markup_percentage: number
              shop_id: number
              tenant_id: number
              updated_at: string
            }[]
            SetofOptions: {
              from: "*"
              to: "shop_pricing_rules"
              isOneToOne: false
              isSetofReturn: true
            }
          }
        | {
            Args: {
              p_default_show_quantity?: boolean
              p_is_auto_publish: boolean
              p_markup_percentage: number
              p_shop_id: number
            }
            Returns: {
              created_at: string
              default_add_quantity: number
              default_show_quantity: boolean
              dropship_markup_percentage: number
              id: number
              is_auto_publish: boolean
              markup_percentage: number
              shop_id: number
              tenant_id: number
              updated_at: string
            }[]
            SetofOptions: {
              from: "*"
              to: "shop_pricing_rules"
              isOneToOne: false
              isSetofReturn: true
            }
          }
        | {
            Args: {
              p_default_add_quantity?: number
              p_default_show_quantity?: boolean
              p_is_auto_publish: boolean
              p_markup_percentage: number
              p_shop_id: number
            }
            Returns: {
              created_at: string
              default_add_quantity: number
              default_show_quantity: boolean
              dropship_markup_percentage: number
              id: number
              is_auto_publish: boolean
              markup_percentage: number
              shop_id: number
              tenant_id: number
              updated_at: string
            }[]
            SetofOptions: {
              from: "*"
              to: "shop_pricing_rules"
              isOneToOne: false
              isSetofReturn: true
            }
          }
        | {
            Args: {
              p_default_add_quantity?: number
              p_default_show_quantity?: boolean
              p_dropship_markup_percentage?: number
              p_is_auto_publish: boolean
              p_markup_percentage: number
              p_shop_id: number
            }
            Returns: {
              created_at: string
              default_add_quantity: number
              default_show_quantity: boolean
              dropship_markup_percentage: number
              id: number
              is_auto_publish: boolean
              markup_percentage: number
              shop_id: number
              tenant_id: number
              updated_at: string
            }[]
            SetofOptions: {
              from: "*"
              to: "shop_pricing_rules"
              isOneToOne: false
              isSetofReturn: true
            }
          }
      upsert_shop_product_listing:
        | {
            Args: {
              p_display_quantity_override?: number
              p_global_stock_allocation_id?: number
              p_global_stock_id?: number
              p_id?: number
              p_is_active?: boolean
              p_is_price_locked?: boolean
              p_is_quantity_locked?: boolean
              p_minimum_sell_price_amount?: number
              p_minimum_sell_price_currency_id?: number
              p_product_id?: number
              p_quantity_override_type?: string
              p_sell_price_amount?: number
              p_sell_price_currency_id?: number
              p_shop_id: number
              p_show_quantity?: boolean
              p_tenant_id: number
            }
            Returns: {
              created_at: string
              display_quantity_override: number | null
              global_stock_allocation_id: number | null
              global_stock_id: number | null
              grade_tag_id: number | null
              id: number
              is_active: boolean
              is_price_locked: boolean
              is_quantity_locked: boolean
              minimum_sell_price_amount: number | null
              minimum_sell_price_currency_id: number | null
              product_id: number
              quantity_override_type: string
              sell_price_amount: number
              sell_price_currency_id: number
              shop_id: number
              show_quantity: boolean | null
              tenant_id: number
              updated_at: string
            }[]
            SetofOptions: {
              from: "*"
              to: "shop_product_listings"
              isOneToOne: false
              isSetofReturn: true
            }
          }
        | {
            Args: {
              p_display_quantity_override?: number
              p_global_stock_allocation_id?: number
              p_global_stock_id?: number
              p_id?: number
              p_is_active?: boolean
              p_is_price_locked?: boolean
              p_is_quantity_locked?: boolean
              p_minimum_sell_price_amount?: number
              p_minimum_sell_price_currency_id?: number
              p_quantity_override_type?: string
              p_sell_price_amount?: number
              p_sell_price_currency_id?: number
              p_shop_id: number
              p_show_quantity?: boolean
              p_tenant_id: number
            }
            Returns: {
              created_at: string
              display_quantity_override: number | null
              global_stock_allocation_id: number | null
              global_stock_id: number | null
              grade_tag_id: number | null
              id: number
              is_active: boolean
              is_price_locked: boolean
              is_quantity_locked: boolean
              minimum_sell_price_amount: number | null
              minimum_sell_price_currency_id: number | null
              product_id: number
              quantity_override_type: string
              sell_price_amount: number
              sell_price_currency_id: number
              shop_id: number
              show_quantity: boolean | null
              tenant_id: number
              updated_at: string
            }[]
            SetofOptions: {
              from: "*"
              to: "shop_product_listings"
              isOneToOne: false
              isSetofReturn: true
            }
          }
        | {
            Args: {
              p_display_quantity_override?: number
              p_global_stock_allocation_id: number
              p_id?: number
              p_is_active?: boolean
              p_minimum_sell_price_amount?: number
              p_minimum_sell_price_currency_id?: number
              p_sell_price_amount: number
              p_sell_price_currency_id: number
              p_shop_id: number
              p_show_quantity?: boolean
              p_tenant_id: number
            }
            Returns: {
              created_at: string
              display_quantity_override: number | null
              global_stock_allocation_id: number | null
              global_stock_id: number | null
              grade_tag_id: number | null
              id: number
              is_active: boolean
              is_price_locked: boolean
              is_quantity_locked: boolean
              minimum_sell_price_amount: number | null
              minimum_sell_price_currency_id: number | null
              product_id: number
              quantity_override_type: string
              sell_price_amount: number
              sell_price_currency_id: number
              shop_id: number
              show_quantity: boolean | null
              tenant_id: number
              updated_at: string
            }[]
            SetofOptions: {
              from: "*"
              to: "shop_product_listings"
              isOneToOne: false
              isSetofReturn: true
            }
          }
        | {
            Args: {
              p_display_quantity_override?: number
              p_global_stock_allocation_id: number
              p_id?: number
              p_is_active?: boolean
              p_is_price_locked?: boolean
              p_is_quantity_locked?: boolean
              p_minimum_sell_price_amount?: number
              p_minimum_sell_price_currency_id?: number
              p_quantity_override_type?: string
              p_sell_price_amount: number
              p_sell_price_currency_id: number
              p_shop_id: number
              p_show_quantity?: boolean
              p_tenant_id: number
            }
            Returns: {
              created_at: string
              display_quantity_override: number | null
              global_stock_allocation_id: number | null
              global_stock_id: number | null
              grade_tag_id: number | null
              id: number
              is_active: boolean
              is_price_locked: boolean
              is_quantity_locked: boolean
              minimum_sell_price_amount: number | null
              minimum_sell_price_currency_id: number | null
              product_id: number
              quantity_override_type: string
              sell_price_amount: number
              sell_price_currency_id: number
              shop_id: number
              show_quantity: boolean | null
              tenant_id: number
              updated_at: string
            }[]
            SetofOptions: {
              from: "*"
              to: "shop_product_listings"
              isOneToOne: false
              isSetofReturn: true
            }
          }
      upsert_stock_location: {
        Args: {
          p_code: string
          p_id?: number
          p_is_active?: boolean
          p_is_default?: boolean
          p_is_pickable?: boolean
          p_kind?: Database["public"]["Enums"]["stock_location_kind"]
          p_name: string
          p_parent_location_id?: number
          p_sort_order?: number
          p_tenant_id: number
        }
        Returns: {
          code: string
          created_at: string
          id: number
          is_active: boolean
          is_default: boolean
          is_pickable: boolean
          kind: Database["public"]["Enums"]["stock_location_kind"]
          name: string
          parent_location_id: number | null
          sort_order: number
          tenant_id: number
          updated_at: string
        }
        SetofOptions: {
          from: "*"
          to: "stock_locations"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      upsert_stock_physical_count_line: {
        Args: {
          p_count_id: number
          p_counted_qty: number
          p_recount_qty?: number
          p_stock_id: number
        }
        Returns: Json
      }
      upsert_tenant_role_grant: {
        Args: {
          p_action: string
          p_allowed: boolean
          p_module_key: string
          p_tenant_role_id: number
        }
        Returns: {
          action: string
          allowed: boolean
          created_at: string
          id: number
          module_key: string
          tenant_role_id: number
          updated_at: string
          updated_by_email: string | null
        }
        SetofOptions: {
          from: "*"
          to: "tenant_role_grants"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      user_can_access_tenant_fetch: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      user_can_manage_books_tenant: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      user_can_manage_parent_tenant: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      user_can_manage_shop_tenant: {
        Args: { p_tenant_id: number }
        Returns: boolean
      }
      user_is_tenant_admin: { Args: { p_tenant_id: number }; Returns: boolean }
      validate_preorder_stock_picks: {
        Args: { p_stock_picks: Json }
        Returns: boolean
      }
      validate_preorder_vendor_placements: {
        Args: { p_placements: Json }
        Returns: boolean
      }
      void_bill: { Args: { p_bill_id: number }; Returns: undefined }
      void_customer_receipt: {
        Args: { p_payment_id: number; p_reason: string; p_tenant_id: number }
        Returns: Json
      }
      void_global_invoice: {
        Args: { p_invoice_id: number }
        Returns: undefined
      }
      void_pp_ar_bill: {
        Args: { p_bill_id: number; p_reason?: string; p_tenant_id: number }
        Returns: Json
      }
      void_pp_store_ap_bill: {
        Args: { p_bill_id: number; p_tenant_id: number }
        Returns: Json
      }
      void_sales_invoice: { Args: { p_invoice_id: number }; Returns: undefined }
      void_shipment_ap_bill_v2: {
        Args: { p_bill_id: number; p_shipment_id: number }
        Returns: Json
      }
    }
    Enums: {
      app_role:
        | "superadmin"
        | "admin"
        | "owner"
        | "staff"
        | "viewer"
        | "investor"
        | "manager"
        | "cashier"
      bill_brand_term_kind:
        | "warranty"
        | "returns"
        | "repair"
        | "payment"
        | "delivery"
        | "other"
      bill_document_kind: "standard" | "credit_note" | "debit_note"
      bill_settlement_kind: "take" | "condition"
      cashbook_account_class: "tenant_asset" | "profile_custody"
      collection_source_type: "billing_profile" | "recipient" | "profile"
      costing_file_item_status: "pending" | "accepted" | "rejected"
      costing_file_status:
        | "draft"
        | "customer_submitted"
        | "in_review"
        | "priced"
        | "offered"
        | "accepted"
        | "po_placed"
        | "cancelled"
        | "completed"
      customer_group_role: "admin" | "manager" | "staff"
      demand_bucket_source_type:
        | "shop_order_item"
        | "pbc_costing_item"
        | "manual"
      demand_bucket_status: "open" | "popped" | "cancelled"
      dropship_settlement_charge_payer: "recipient" | "merchant" | "company"
      dropship_settlement_charge_type:
        | "delivery"
        | "print"
        | "packing"
        | "return"
        | "cod"
      dropship_settlement_status: "draft" | "confirmed"
      global_fulfillment_status: "pending" | "packed" | "shipped" | "delivered"
      global_invoice_status:
        | "draft"
        | "proforma_generated"
        | "issued"
        | "voided"
      global_invoice_type: "wholesale" | "retail" | "dropship" | "ap"
      global_shipment_cost_bucket:
        | "material"
        | "freight"
        | "customs"
        | "handling"
        | "finance"
        | "other"
      global_shipment_cost_component:
        | "subtotal"
        | "carriage"
        | "vat_tax"
        | "misc"
      global_shipment_cost_type:
        | "product"
        | "cargo"
        | "duty"
        | "insurance"
        | "labor"
        | "washing"
        | "transport"
        | "handling"
        | "local"
      global_shipment_item_add_method: "order" | "costing" | "manual"
      global_shipment_outcome_kind: "sellable" | "unsellable"
      global_shipment_outcome_reason:
        | "general"
        | "vendor_discount"
        | "missing"
        | "damaged"
        | "other"
        | "ordered"
      global_shipment_type: "local" | "international" | "transfer" | "thrift"
      global_source_module: "wholesale" | "retail" | "commerce"
      investor_payment_method: "cash" | "bank" | "mobile_banking" | "other"
      investor_transaction_type:
        | "deposit"
        | "withdrawal"
        | "profit_payout"
        | "capital_in"
        | "capital_adjustment"
        | "withdrawal_paid"
        | "profit_reinvest"
        | "manual_adjustment"
      invoice_charge_type: "cod" | "packing" | "print" | "delivery" | "other"
      koba_order_status:
        | "pending"
        | "confirmed"
        | "processing"
        | "shipped"
        | "delivered"
        | "cancelled"
      notification_audience:
        | "child_only"
        | "parent_only"
        | "child_and_parent"
        | "assignee_only"
      pbc_offer_pricing_mode: "landed_cost_plus" | "gbp_vat_then_profit"
      preorder_demand_source_type: "shop_order_item" | "pbc_costing_item"
      profile_party_type:
        | "tenant"
        | "customer"
        | "company"
        | "vendor"
        | "cargo"
        | "courier"
        | "investor"
        | "staff"
        | "pp_customer"
        | "pp_supplier"
        | "pp_cargo"
        | "external"
      retail_billing_mode: "account" | "direct"
      shipment_investment_status: "active" | "closed" | "cancelled"
      shop_cart_status: "active" | "converted" | "abandoned"
      shop_order_mode_enum:
        | "procurement_intent"
        | "checkout_fixed"
        | "checkout_wholesale"
      shop_order_status:
        | "draft"
        | "submitted"
        | "cancelled"
        | "priced"
        | "negotiating"
        | "confirmed"
        | "placed"
        | "fulfilled"
        | "processing"
        | "shipped"
        | "delivered"
        | "payment_received"
        | "ready_for_pickup"
        | "returned"
        | "costing_pending"
        | "countered"
        | "final_offered"
        | "procuring"
        | "ordered"
        | "packed"
        | "reseller_paid"
        | "dispatch"
        | "closed"
        | "resell_discount_requested"
      shop_type_enum: "vendor_catalog" | "fixed_price" | "dropship"
      stock_availability: "sellable" | "held" | "unsellable"
      stock_location_kind:
        | "warehouse"
        | "zone"
        | "shelf"
        | "level"
        | "bin"
        | "returns"
      stock_movement_type:
        | "receive_putaway"
        | "location_transfer"
        | "availability_transfer"
        | "adjustment"
        | "return_inbound"
        | "receive_rollback"
        | "grade_change"
        | "issue_outbound"
        | "vendor_return"
      stock_physical_count_status:
        | "draft"
        | "counting"
        | "pending_approval"
        | "posted"
        | "cancelled"
      thrift_condition: "NEW_WITH_TAGS" | "EXCELLENT" | "GOOD" | "FAIR"
      thrift_delivery_status:
        | "PENDING"
        | "SHIPPED"
        | "DELIVERED"
        | "RETURNED"
        | "PARTIALLY_RETURNED"
      thrift_item_status: "SOLD" | "RETURNED"
      thrift_ledger_source: "INVOICE" | "SHIPMENT" | "OPERATIONAL"
      thrift_ledger_type: "REVENUE" | "EXPENSE" | "REFUND" | "LOSS"
      thrift_payment_status: "UNPAID" | "PAID" | "REFUNDED"
      thrift_return_action: "RESTOCK" | "WRITE_OFF"
      thrift_section: "MALE" | "FEMALE" | "UNISEX" | "KIDS" | "HOME"
      thrift_stock_status:
        | "AVAILABLE"
        | "OUT_OF_STOCK"
        | "DAMAGED"
        | "STOLEN"
        | "SOLD"
        | "RESERVED"
      thrift_stock_type: "SINGLE" | "BULK"
      thrift_transaction_method: "CASH" | "CARD" | "MOBILE_BANKING" | "COD"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      app_role: [
        "superadmin",
        "admin",
        "owner",
        "staff",
        "viewer",
        "investor",
        "manager",
        "cashier",
      ],
      bill_brand_term_kind: [
        "warranty",
        "returns",
        "repair",
        "payment",
        "delivery",
        "other",
      ],
      bill_document_kind: ["standard", "credit_note", "debit_note"],
      bill_settlement_kind: ["take", "condition"],
      cashbook_account_class: ["tenant_asset", "profile_custody"],
      collection_source_type: ["billing_profile", "recipient", "profile"],
      costing_file_item_status: ["pending", "accepted", "rejected"],
      costing_file_status: [
        "draft",
        "customer_submitted",
        "in_review",
        "priced",
        "offered",
        "accepted",
        "po_placed",
        "cancelled",
        "completed",
      ],
      customer_group_role: ["admin", "manager", "staff"],
      demand_bucket_source_type: [
        "shop_order_item",
        "pbc_costing_item",
        "manual",
      ],
      demand_bucket_status: ["open", "popped", "cancelled"],
      dropship_settlement_charge_payer: ["recipient", "merchant", "company"],
      dropship_settlement_charge_type: [
        "delivery",
        "print",
        "packing",
        "return",
        "cod",
      ],
      dropship_settlement_status: ["draft", "confirmed"],
      global_fulfillment_status: ["pending", "packed", "shipped", "delivered"],
      global_invoice_status: [
        "draft",
        "proforma_generated",
        "issued",
        "voided",
      ],
      global_invoice_type: ["wholesale", "retail", "dropship", "ap"],
      global_shipment_cost_bucket: [
        "material",
        "freight",
        "customs",
        "handling",
        "finance",
        "other",
      ],
      global_shipment_cost_component: [
        "subtotal",
        "carriage",
        "vat_tax",
        "misc",
      ],
      global_shipment_cost_type: [
        "product",
        "cargo",
        "duty",
        "insurance",
        "labor",
        "washing",
        "transport",
        "handling",
        "local",
      ],
      global_shipment_item_add_method: ["order", "costing", "manual"],
      global_shipment_outcome_kind: ["sellable", "unsellable"],
      global_shipment_outcome_reason: [
        "general",
        "vendor_discount",
        "missing",
        "damaged",
        "other",
        "ordered",
      ],
      global_shipment_type: ["local", "international", "transfer", "thrift"],
      global_source_module: ["wholesale", "retail", "commerce"],
      investor_payment_method: ["cash", "bank", "mobile_banking", "other"],
      investor_transaction_type: [
        "deposit",
        "withdrawal",
        "profit_payout",
        "capital_in",
        "capital_adjustment",
        "withdrawal_paid",
        "profit_reinvest",
        "manual_adjustment",
      ],
      invoice_charge_type: ["cod", "packing", "print", "delivery", "other"],
      koba_order_status: [
        "pending",
        "confirmed",
        "processing",
        "shipped",
        "delivered",
        "cancelled",
      ],
      notification_audience: [
        "child_only",
        "parent_only",
        "child_and_parent",
        "assignee_only",
      ],
      pbc_offer_pricing_mode: ["landed_cost_plus", "gbp_vat_then_profit"],
      preorder_demand_source_type: ["shop_order_item", "pbc_costing_item"],
      profile_party_type: [
        "tenant",
        "customer",
        "company",
        "vendor",
        "cargo",
        "courier",
        "investor",
        "staff",
        "pp_customer",
        "pp_supplier",
        "pp_cargo",
        "external",
      ],
      retail_billing_mode: ["account", "direct"],
      shipment_investment_status: ["active", "closed", "cancelled"],
      shop_cart_status: ["active", "converted", "abandoned"],
      shop_order_mode_enum: [
        "procurement_intent",
        "checkout_fixed",
        "checkout_wholesale",
      ],
      shop_order_status: [
        "draft",
        "submitted",
        "cancelled",
        "priced",
        "negotiating",
        "confirmed",
        "placed",
        "fulfilled",
        "processing",
        "shipped",
        "delivered",
        "payment_received",
        "ready_for_pickup",
        "returned",
        "costing_pending",
        "countered",
        "final_offered",
        "procuring",
        "ordered",
        "packed",
        "reseller_paid",
        "dispatch",
        "closed",
        "resell_discount_requested",
      ],
      shop_type_enum: ["vendor_catalog", "fixed_price", "dropship"],
      stock_availability: ["sellable", "held", "unsellable"],
      stock_location_kind: [
        "warehouse",
        "zone",
        "shelf",
        "level",
        "bin",
        "returns",
      ],
      stock_movement_type: [
        "receive_putaway",
        "location_transfer",
        "availability_transfer",
        "adjustment",
        "return_inbound",
        "receive_rollback",
        "grade_change",
        "issue_outbound",
        "vendor_return",
      ],
      stock_physical_count_status: [
        "draft",
        "counting",
        "pending_approval",
        "posted",
        "cancelled",
      ],
      thrift_condition: ["NEW_WITH_TAGS", "EXCELLENT", "GOOD", "FAIR"],
      thrift_delivery_status: [
        "PENDING",
        "SHIPPED",
        "DELIVERED",
        "RETURNED",
        "PARTIALLY_RETURNED",
      ],
      thrift_item_status: ["SOLD", "RETURNED"],
      thrift_ledger_source: ["INVOICE", "SHIPMENT", "OPERATIONAL"],
      thrift_ledger_type: ["REVENUE", "EXPENSE", "REFUND", "LOSS"],
      thrift_payment_status: ["UNPAID", "PAID", "REFUNDED"],
      thrift_return_action: ["RESTOCK", "WRITE_OFF"],
      thrift_section: ["MALE", "FEMALE", "UNISEX", "KIDS", "HOME"],
      thrift_stock_status: [
        "AVAILABLE",
        "OUT_OF_STOCK",
        "DAMAGED",
        "STOLEN",
        "SOLD",
        "RESERVED",
      ],
      thrift_stock_type: ["SINGLE", "BULK"],
      thrift_transaction_method: ["CASH", "CARD", "MOBILE_BANKING", "COD"],
    },
  },
} as const
