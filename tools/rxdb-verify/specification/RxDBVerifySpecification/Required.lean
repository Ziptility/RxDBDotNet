module

public import LeanIntent.Required
public import RxDBVerifySpecification.Deliverables

public section

namespace RxDBVerifySpecification.Required

open LeanIntent RxDBVerifySpecification.Spec RxDBVerifySpecification.Adequacy
  RxDBVerifySpecification.BlindSecondModel RxDBVerifySpecification.Comparison
  RxDBVerifySpecification.Deliverables

@[expose] noncomputable def iso8601Required : LeanIntent.Required iso8601Deliverable where
  o2 := iso8601_o2
  o2Run := .proved iso8601_o2Run
  o3 := iso8601_o3
  o4 := iso8601_o4
  freedom := .eq
  o5 := iso8601_o5_eq
  comparison := .records BlindIso8601.blindIso8601Record
    (.separates iso8601ForwardWitness iso8601_forward_separates)
    (.separates iso8601BackwardWitness iso8601_backward_separates)
  additional :=
    [ ⟨iso8601_verdicts⟩
    , ⟨iso8601_metBy_nil⟩
    , ⟨iso8601_oPair⟩
    , ⟨iso8601_witnessVerdicts⟩
    , ⟨iso8601_healthy_owed⟩
    , ⟨iso8601_healthy_model_pos⟩
    , ⟨iso8601_healthy_model_neg⟩
    , ⟨iso8601_exists_unhealthy⟩
    , ⟨iso8601_refusal_implies_unhealthy⟩
    , ⟨iso8601_extraRefusal_attack⟩
    , ⟨iso8601_alwaysRefuse_attack⟩
    ]

@[expose] noncomputable def cliPathRequired : LeanIntent.Required cliPathDeliverable where
  o2 := cliPath_o2
  o2Run := .proved cliPath_o2Run
  o3 := cliPath_o3
  o4 := cliPath_o4
  freedom := .eq
  o5 := cliPath_o5_eq
  comparison := .records BlindCliPath.blindCliPathRecord
    (.separates cliPathForwardWitness cliPath_forward_separates)
    (.separates cliPathBackwardWitness cliPath_backward_separates)
  additional :=
    [ ⟨cliPath_verdicts⟩
    , ⟨cliPath_metBy_nil⟩
    , ⟨cliPath_oPair⟩
    , ⟨cliPath_witnessVerdicts⟩
    , ⟨cliPath_healthy_owed⟩
    , ⟨cliPath_healthy_model_pos⟩
    , ⟨cliPath_healthy_model_neg⟩
    , ⟨cliPath_exists_unhealthy⟩
    , ⟨cliPath_refusal_implies_unhealthy⟩
    , ⟨cliPath_extraRefusal_attack⟩
    , ⟨cliPath_alwaysRefuse_attack⟩
    ]

@[expose] def tlaIdentRequired : LeanIntent.Required tlaIdentDeliverable where
  o2 := tlaIdent_o2
  o2Run := .proved tlaIdent_o2Run
  o3 := tlaIdent_o3
  o4 := tlaIdent_o4
  freedom := .eq
  o5 := tlaIdent_o5_eq
  comparison := .records BlindTlaIdent.blindTlaIdentRecord
    (.implies tlaIdent_implies_blind)
    (.implies blind_implies_tlaIdent)
  additional :=
    [ ⟨tlaIdent_verdicts⟩
    , ⟨tlaIdent_metBy_nil⟩
    , ⟨tlaIdent_oPair⟩
    , ⟨tlaIdent_witnessVerdicts⟩
    , ⟨tlaIdent_healthy_owed⟩
    , ⟨tlaIdent_healthy_model_pos⟩
    , ⟨tlaIdent_healthy_model_neg⟩
    , ⟨tlaIdent_exists_unhealthy⟩
    , ⟨tlaIdent_refusal_implies_unhealthy⟩
    , ⟨tlaIdent_extraRefusal_attack⟩
    , ⟨tlaIdent_alwaysRefuse_attack⟩
    , ⟨@tlaIdent_no_injection⟩
    , ⟨tlaIdent_spliceInjection_attacks⟩
    ]

@[expose] def ordinalCompressRequired : LeanIntent.Required ordinalCompressDeliverable where
  o2 := ordinalCompress_o2
  o2Run := .proved ordinalCompress_o2Run
  o3 := ordinalCompress_o3
  o4 := ordinalCompress_o4
  freedom := .eq
  o5 := ordinalCompress_o5_eq
  comparison := .records BlindOrdinalCompress.blindOrdinalCompressRecord
    (.implies ordinalCompress_implies_blind)
    (.implies blind_implies_ordinalCompress)
  additional :=
    [ ⟨ordinalCompress_verdicts⟩
    , ⟨ordinalCompress_metBy_nil⟩
    , ⟨ordinalSorted_oPair⟩
    , ⟨ordinalExact_oPair⟩
    , ⟨ordinalContiguous_oPair⟩
    , ⟨ordinalFull_oPair⟩
    , ⟨ordinalSorted_witnessVerdicts⟩
    , ⟨ordinalExact_witnessVerdicts⟩
    , ⟨ordinalContiguous_witnessVerdicts⟩
    , ⟨ordinalFull_witnessVerdicts⟩
    , ⟨@ordinalCompress_order_preserving⟩
    ]

@[expose] def tickCompressRequired : LeanIntent.Required tickCompressDeliverable where
  o2 := tickCompress_o2
  o2Run := .proved tickCompress_o2Run
  o3 := tickCompress_o3
  o4 := tickCompress_o4
  freedom := .eq
  o5 := tickCompress_o5_eq
  comparison := .records BlindTickCompress.blindTickCompressRecord
    (.implies tickCompress_implies_blind)
    (.implies blind_implies_tickCompress)
  additional :=
    [ ⟨tickCompress_verdicts⟩
    , ⟨tickCompress_metBy_nil⟩
    , ⟨tickSorted_oPair⟩
    , ⟨tickExact_oPair⟩
    , ⟨tickContiguous_oPair⟩
    , ⟨tickFull_oPair⟩
    , ⟨tickSorted_witnessVerdicts⟩
    , ⟨tickExact_witnessVerdicts⟩
    , ⟨tickContiguous_witnessVerdicts⟩
    , ⟨tickFull_witnessVerdicts⟩
    , ⟨@tickCompress_order_preserving⟩
    ]

@[expose] def assumedVersionRequired : LeanIntent.Required assumedVersionDeliverable where
  o2 := assumedVersion_o2
  o2Run := .proved assumedVersion_o2Run
  o3 := assumedVersion_o3
  o4 := assumedVersion_o4
  freedom := .eq
  o5 := assumedVersion_o5_eq
  comparison := .records BlindAssumedVersion.blindAssumedVersionRecord
    (.implies assumedVersion_implies_blind)
    (.implies blind_implies_assumedVersion)
  additional :=
    [ ⟨assumedVersion_verdicts⟩
    , ⟨assumedVersion_metBy_nil⟩
    , ⟨assumedVersion_oPair⟩
    , ⟨assumedVersion_witnessVerdicts⟩
    , ⟨@assumedVersion_exact_priority⟩
    , ⟨@assumedVersion_no_subms_fallback⟩
    ]

@[expose] def tlcOutcomeRequired : LeanIntent.Required tlcOutcomeDeliverable where
  o2 := tlcOutcome_o2
  o2Run := .proved tlcOutcome_o2Run
  o3 := tlcOutcome_o3
  o4 := tlcOutcome_o4
  freedom := .eq
  o5 := tlcOutcome_o5_eq
  comparison := .records BlindTlcOutcome.blindTlcOutcomeRecord
    (.implies tlcOutcome_implies_blind)
    (.implies blind_implies_tlcOutcome)
  additional :=
    [ ⟨tlcOutcome_verdicts⟩
    , ⟨tlcOutcome_metBy_nil⟩
    , ⟨tlcOutcome_oPair⟩
    , ⟨tlcOutcome_witnessVerdicts⟩
    , ⟨tlcOutcome_healthy_owed⟩
    , ⟨tlcOutcome_healthy_model_pos⟩
    , ⟨tlcOutcome_healthy_model_neg⟩
    , ⟨tlcOutcome_exists_unhealthy⟩
    , ⟨tlcOutcome_refusal_implies_unhealthy⟩
    , ⟨tlcOutcome_extraRefusal_attack⟩
    , ⟨tlcOutcome_alwaysRefuse_attack⟩
    ]

end RxDBVerifySpecification.Required
