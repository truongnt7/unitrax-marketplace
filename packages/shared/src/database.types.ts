
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "api": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "accept_quote":
{ Args: { "p_quote_id": string }; Returns: unknown
                          SetofOptions: {
        from: "*"
        to: "bookings"
        isOneToOne: true
        isSetofReturn: false
      } },
"caller_has_any_role":
{ Args: { "p_roles": (string)[] }; Returns: boolean
                           },
"cancel_booking":
{ Args: { "p_booking_id": string }; Returns: unknown
                          SetofOptions: {
        from: "*"
        to: "bookings"
        isOneToOne: true
        isSetofReturn: false
      } },
"confirm_booking":
{ Args: { "p_booking_id": string,"p_otp": string }; Returns: unknown
                          SetofOptions: {
        from: "*"
        to: "bookings"
        isOneToOne: true
        isSetofReturn: false
      } },
"create_listing":
{ Args: { "p_payload": Json }; Returns: unknown
                          SetofOptions: {
        from: "*"
        to: "listings"
        isOneToOne: true
        isSetofReturn: false
      } },
"create_offer":
{ Args: { "p_payload": Json }; Returns: unknown
                          SetofOptions: {
        from: "*"
        to: "offers"
        isOneToOne: true
        isSetofReturn: false
      } },
"get_counterparty_contact":
{ Args: { "p_booking_id": string }; Returns: Json
                           },
"map_listing_clusters":
{ Args: { "p_bbox": Json,"p_filters": Json,"p_zoom": number }; Returns: {
              "count": number,"province": string
            }[]
                           },
"publish_listing":
{ Args: { "p_listing_id": string }; Returns: unknown
                          SetofOptions: {
        from: "*"
        to: "listings"
        isOneToOne: true
        isSetofReturn: false
      } },
"resend_booking_otp":
{ Args: { "p_booking_id": string }; Returns: undefined
                           },
"search_listings":
{ Args: { "p_filters": Json }; Returns: {
              "created_at": string,"distance_km": number,"dropoff_province": string,"dropoff_snapped": unknown,"id": string,"match_reasons": (string)[],"mode": string,"pickup_province": string,"pickup_snapped": unknown,"vehicle_type": string,"weight_kg": number
            }[]
                           },
"search_offers":
{ Args: { "p_filters": Json }; Returns: {
              "created_at": string,"distance_km": number,"dropoff_province": string,"dropoff_snapped": unknown,"id": string,"match_reasons": (string)[],"mode": string,"pickup_province": string,"pickup_snapped": unknown,"vehicle_type": string,"weight_kg": number
            }[]
                           },
"snap_point":
{ Args: { "p_point": unknown }; Returns: unknown
                           },
"submit_quote":
{ Args: { "p_carrier_org_id"?: string,"p_listing_id": string,"p_note": string,"p_price_vnd": number,"p_valid_until": string,"p_vehicle_id": string }; Returns: unknown
                          SetofOptions: {
        from: "*"
        to: "quotes"
        isOneToOne: true
        isSetofReturn: false
      } },
"withdraw_quote":
{ Args: { "p_quote_id": string }; Returns: unknown
                          SetofOptions: {
        from: "*"
        to: "quotes"
        isOneToOne: true
        isSetofReturn: false
      } }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        },"graphql_public": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "graphql":
{ Args: { "extensions"?: Json,"operationName"?: string,"query"?: string,"variables"?: Json }; Returns: Json
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        },"public": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "dblink":
{ Args: { "": string }; Returns: Record<string, unknown>[]
                           },
"dblink_cancel_query":
{ Args: { "": string }; Returns: string
                           },
"dblink_close":
{ Args: { "": string }; Returns: string
                           },
"dblink_connect":
{ Args: { "": string }; Returns: string
                           },
"dblink_connect_u":
{ Args: { "": string }; Returns: string
                           },
"dblink_current_query":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"dblink_disconnect":
{ Args: Record<PropertyKey, never>; Returns: string
                           } |
{ Args: { "": string }; Returns: string
                           },
"dblink_error_message":
{ Args: { "": string }; Returns: string
                           },
"dblink_exec":
{ Args: { "": string }; Returns: string
                           },
"dblink_fdw_validator":
{ Args: { "catalog": unknown,"options": (string)[] }; Returns: undefined
                           },
"dblink_get_connections":
{ Args: Record<PropertyKey, never>; Returns: (string)[]
                           },
"dblink_get_notify":
{ Args: { "conname": string }; Returns: Record<string, unknown>[]
                           } |
{ Args: Record<PropertyKey, never>; Returns: Record<string, unknown>[]
                           },
"dblink_get_pkey":
{ Args: { "": string }; Returns: Database["public"]['CompositeTypes']["dblink_pkey_results"][]
                          SetofOptions: {
        from: "*"
        to: "dblink_pkey_results"
        isOneToOne: false
        isSetofReturn: true
      } },
"dblink_get_result":
{ Args: { "": string }; Returns: Record<string, unknown>[]
                           },
"dblink_is_busy":
{ Args: { "": string }; Returns: number
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            "dblink_pkey_results": {
                        "position": number | null,"colname": string | null
                      }
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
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
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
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
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "api": {
          Enums: {
            
          }
        },"graphql_public": {
          Enums: {
            
          }
        },"public": {
          Enums: {
            
          }
        }
} as const
