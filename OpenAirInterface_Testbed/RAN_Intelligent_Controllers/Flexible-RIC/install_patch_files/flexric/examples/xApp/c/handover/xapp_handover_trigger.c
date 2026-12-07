// NIST-developed software is provided by NIST as a public service. You may use,
// copy, and distribute copies of the software in any medium, provided that you
// keep intact this entire notice. You may improve, modify, and create derivative
// works of the software or any portion of the software, and you may copy and
// distribute such modifications or works. Modified works should carry a notice
// stating that you changed the software and should note the date and nature of
// any such change. Please explicitly acknowledge the National Institute of
// Standards and Technology as the source of the software.
//
// NIST-developed software is expressly provided "AS IS." NIST MAKES NO WARRANTY
// OF ANY KIND, EXPRESS, IMPLIED, IN FACT, OR ARISING BY OPERATION OF LAW,
// INCLUDING, WITHOUT LIMITATION, THE IMPLIED WARRANTY OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, NON-INFRINGEMENT, AND DATA ACCURACY. NIST
// NEITHER REPRESENTS NOR WARRANTS THAT THE OPERATION OF THE SOFTWARE WILL BE
// UNINTERRUPTED OR ERROR-FREE, OR THAT ANY DEFECTS WILL BE CORRECTED. NIST DOES
// NOT WARRANT OR MAKE ANY REPRESENTATIONS REGARDING THE USE OF THE SOFTWARE OR
// THE RESULTS THEREOF, INCLUDING BUT NOT LIMITED TO THE CORRECTNESS, ACCURACY,
// RELIABILITY, OR USEFULNESS OF THE SOFTWARE.
//
// You are solely responsible for determining the appropriateness of using and
// distributing the software and you assume all risks associated with its use,
// including but not limited to the risks and costs of program errors, compliance
// with applicable laws, damage to or loss of data, programs or equipment, and
// the unavailability or interruption of operation. This software is not intended
// to be used in any situation where a failure could cause risk of injury or
// damage to property. The software developed by NIST employees is not subject to
// copyright protection within the United States.

#include "../../../../src/sm/rc_sm/ie/ir/ran_param_list.h"
#include "../../../../src/sm/rc_sm/ie/ir/ran_param_struct.h"
#include "../../../../src/sm/rc_sm/ie/rc_data_ie.h"
#include "../../../../src/sm/rc_sm/rc_sm_id.h"
#include "../../../../src/util/byte_array.h"
#include "../../../../src/util/e.h"
#include "../../../../src/xApp/e42_xapp_api.h"
#include <errno.h>
#include <inttypes.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <unistd.h>

#define SERVER_PORT 49160
// curl -X POST http://localhost:49160 -H "Content-Type: application/json" -d '{"ue_id":1,"target_cell":11111112}'

static volatile sig_atomic_t keep_running = 1;

void int_handler(int sig) {
  (void)sig;
  keep_running = 0;
}

static bool read_json_uint64(const char *buffer, const char *name, uint64_t *value) {
  char key[64];
  snprintf(key, sizeof(key), "\"%s\"", name);
  char *position = strstr(buffer, key);
  if (position == NULL) {
    return false;
  }

  position += strlen(key);
  while (*position == ':' || *position == ' ' || *position == '"' || *position == '\r' || *position == '\n') {
    position++;
  }

  char *end = NULL;
  *value = strtoull(position, &end, 10);
  return end != position;
}

typedef enum { CONNECTED_MODE_MOBILITY = 3 } rc_ctrl_service_style_id_e;

typedef enum { QOS_FLOW_ID_1 = 1, QOS_FLOW_ID_10 = 10 } qos_flow_id_e;

typedef enum { DRB_ID_3 = 3 } drb_id_e;

typedef enum { PDU_SESSION_ID_5 = 5 } pdu_session_id_e;

static e2sm_rc_ctrl_hdr_frmt_1_t gen_rc_ctrl_hdr_frmt_1(ue_id_e2sm_t ue_id, uint32_t ric_style_type,
                                                        uint16_t ctrl_act_id) {
  e2sm_rc_ctrl_hdr_frmt_1_t dst = {0};

  // Clause 9.2.1.6.1 Control Header Format 1
  dst.ue_id = cp_ue_id_e2sm(&ue_id); // 9.3.10: UE ID (defined in [4] Clause 6.2.2.6)

  // 9.3.3: RIC Style Type (defined in [4] Clause 6.2.2.2)
  dst.ric_style_type = ric_style_type;
  // 9.3.6: Control Action ID
  dst.ctrl_act_id = ctrl_act_id;

  return dst;
}

static e2sm_rc_ctrl_hdr_t gen_rc_ctrl_hdr(e2sm_rc_ctrl_hdr_e hdr_frmt, ue_id_e2sm_t ue_id, uint32_t ric_style_type,
                                          uint16_t ctrl_act_id) {
  e2sm_rc_ctrl_hdr_t dst = {0};

  // Clause 9.2.1.6.1 Control Header Format 1
  if (hdr_frmt == FORMAT_1_E2SM_RC_CTRL_HDR) {
    dst.format = FORMAT_1_E2SM_RC_CTRL_HDR;
    dst.frmt_1 = gen_rc_ctrl_hdr_frmt_1(ue_id, ric_style_type, ctrl_act_id);
  } else {
    assert(0 != 0 && "not implemented the fill func for this ctrl hdr frmt");
  }

  return dst;
}

static void set_EUTRA_CGI(seq_ran_param_t *EUTRA_CGI, uint64_t target_cell_id) {
  // Input validation
  assert(EUTRA_CGI != NULL);

  // Validate flag_false is allocated
  if (EUTRA_CGI->ran_param_val.flag_false == NULL) {
    EUTRA_CGI->ran_param_val.flag_false = calloc(1, sizeof(ran_parameter_value_t));
    assert(EUTRA_CGI->ran_param_val.flag_false != NULL && "Memory exhausted");
  }

  EUTRA_CGI->ran_param_val.flag_false->type = BIT_STRING_RAN_PARAMETER_VALUE;

  // Convert target cell to byte array
  byte_array_t target_ba = {0};

  // Pack uint64_t to big-endian byte array
  int n_bytes = 0;
  uint64_t temp = target_cell_id;
  if (temp == 0) {
    n_bytes = 1;
  } else {
    while (temp > 0) {
      temp >>= 8;
      n_bytes++;
    }
  }

  target_ba.len = n_bytes;
  target_ba.buf = malloc(n_bytes);
  uint64_t v = target_cell_id;
  for (int i = 0; i < n_bytes; i++) {
    target_ba.buf[n_bytes - 1 - i] = (uint8_t)(v & 0xFF);
    v >>= 8;
  }

  EUTRA_CGI->ran_param_val.flag_false->octet_str_ran.len = target_ba.len;
  EUTRA_CGI->ran_param_val.flag_false->octet_str_ran.buf = target_ba.buf;
}

static void gen_Target_Primary_Cell_ID(seq_ran_param_t *Target_Primary_Cell_ID, global_e2_node_id_t *target_node,
                                       uint64_t target_cell_id, bool aligned_nr_cgi) {
  // 8.4.4.1: Target Primary Cell ID, STRUCTURE (len 1)
  Target_Primary_Cell_ID->ran_param_id = TARGET_PRIMARY_CELL_ID_8_4_4_1; // ID 1
  Target_Primary_Cell_ID->ran_param_val.type = STRUCTURE_RAN_PARAMETER_VAL_TYPE;
  Target_Primary_Cell_ID->ran_param_val.strct = calloc(1, sizeof(ran_param_struct_t));
  assert(Target_Primary_Cell_ID->ran_param_val.strct != NULL && "Memory exhausted");
  Target_Primary_Cell_ID->ran_param_val.strct->sz_ran_param_struct = 1;
  Target_Primary_Cell_ID->ran_param_val.strct->ran_param_struct = calloc(1, sizeof(seq_ran_param_t));
  assert(Target_Primary_Cell_ID->ran_param_val.strct->ran_param_struct != NULL && "Memory exhausted");

  // 8.4.4.1: > CHOICE Target Cell, STRUCTURE (len 1)
  seq_ran_param_t *CHOICE_Target_Cell = &Target_Primary_Cell_ID->ran_param_val.strct->ran_param_struct[0];
  CHOICE_Target_Cell->ran_param_id = CHOICE_TARGET_CELL_8_4_4_1; // ID 2
  CHOICE_Target_Cell->ran_param_val.type = STRUCTURE_RAN_PARAMETER_VAL_TYPE;
  CHOICE_Target_Cell->ran_param_val.strct = calloc(1, sizeof(ran_param_struct_t));
  assert(CHOICE_Target_Cell->ran_param_val.strct != NULL && "Memory exhausted");
  CHOICE_Target_Cell->ran_param_val.strct->sz_ran_param_struct = 1;
  CHOICE_Target_Cell->ran_param_val.strct->ran_param_struct = calloc(1, sizeof(seq_ran_param_t));
  assert(CHOICE_Target_Cell->ran_param_val.strct->ran_param_struct != NULL && "Memory exhausted");

  // 8.4.4.1: >>  NR Cell, STRUCTURE (len 1))
  seq_ran_param_t *NR_Cell = &CHOICE_Target_Cell->ran_param_val.strct->ran_param_struct[0];
  NR_Cell->ran_param_id = NR_CELL_8_4_4_1; // ID 3
  NR_Cell->ran_param_val.type = STRUCTURE_RAN_PARAMETER_VAL_TYPE;
  NR_Cell->ran_param_val.strct = calloc(1, sizeof(ran_param_struct_t));
  assert(NR_Cell->ran_param_val.strct != NULL && "Memory exhausted");
  NR_Cell->ran_param_val.strct->sz_ran_param_struct = 1;
  NR_Cell->ran_param_val.strct->ran_param_struct = calloc(1, sizeof(seq_ran_param_t));

  // 8.4.4.1: >>> NR CGI, ELEMENT   NR CGI is usually written in the format: PLMN ID + NR Cell Identity.
  seq_ran_param_t *NR_CGI = &NR_Cell->ran_param_val.strct->ran_param_struct[0];
  NR_CGI->ran_param_id = NR_CGI_8_4_4_1; // ID 4
  NR_CGI->ran_param_val.type = ELEMENT_KEY_FLAG_FALSE_RAN_PARAMETER_VAL_TYPE;
  NR_CGI->ran_param_val.flag_false = calloc(1, sizeof(ran_parameter_value_t));
  assert(NR_CGI->ran_param_val.flag_false != NULL && "Memory exhausted");
  NR_CGI->ran_param_val.flag_false->type = OCTET_STRING_RAN_PARAMETER_VALUE;

  byte_array_t nr_cgi = {0};
  size_t offset = aligned_nr_cgi ? 1 : 0;
  nr_cgi.len = aligned_nr_cgi ? 9 : 8;
  nr_cgi.buf = calloc(nr_cgi.len, sizeof(uint8_t));
  assert(nr_cgi.buf != NULL && "Memory exhausted");

  // Pack PLMN
  if (target_node != NULL) {
    uint16_t mcc = target_node->plmn.mcc;
    uint16_t mnc = target_node->plmn.mnc;
    uint8_t mnc_digit_len = target_node->plmn.mnc_digit_len;

    uint8_t mcc_d1 = (mcc / 100) % 10;
    uint8_t mcc_d2 = (mcc / 10) % 10;
    uint8_t mcc_d3 = mcc % 10;

    uint8_t mnc_d1, mnc_d2, mnc_d3;
    if (mnc_digit_len == 2) {
      mnc_d1 = (mnc / 10) % 10;
      mnc_d2 = mnc % 10;
      mnc_d3 = 0xF;
    } else {
      mnc_d1 = (mnc / 100) % 10;
      mnc_d2 = (mnc / 10) % 10;
      mnc_d3 = mnc % 10;
    }

    nr_cgi.buf[offset] = (mcc_d2 << 4) | (mcc_d1 & 0x0F);
    nr_cgi.buf[offset + 1] = (mnc_d3 << 4) | (mcc_d3 & 0x0F);
    nr_cgi.buf[offset + 2] = (mnc_d2 << 4) | (mnc_d1 & 0x0F);
  } else {
    nr_cgi.buf[offset] = 0x00;
    nr_cgi.buf[offset + 1] = 0xF1;
    nr_cgi.buf[offset + 2] = 0x10;
  }

  // NR Cell Identity (36 bits)
  uint64_t nci = target_cell_id & 0xFFFFFFFFF; // 36 bits mask
  nr_cgi.buf[offset + 3] = (uint8_t)((nci >> 28) & 0xFF);
  nr_cgi.buf[offset + 4] = (uint8_t)((nci >> 20) & 0xFF);
  nr_cgi.buf[offset + 5] = (uint8_t)((nci >> 12) & 0xFF);
  nr_cgi.buf[offset + 6] = (uint8_t)((nci >> 4) & 0xFF);
  nr_cgi.buf[offset + 7] = (uint8_t)((nci & 0x0F) << 4);

  NR_CGI->ran_param_val.flag_false->octet_str_ran.len = nr_cgi.len;
  NR_CGI->ran_param_val.flag_false->octet_str_ran.buf = nr_cgi.buf;

  return;
}

static void gen_List_of_PDU_sessions_for_handover(seq_ran_param_t *List_PDU_sessions_ho) {
  int num_PDU_session = 1;

  // 8.4.4.1: List of PDU sessions for handover, LIST (len 1)
  List_PDU_sessions_ho->ran_param_id = LIST_OF_PDU_SESSIONS_FOR_HANDOVER_8_4_4_1; // ID 7
  List_PDU_sessions_ho->ran_param_val.type = LIST_RAN_PARAMETER_VAL_TYPE;
  List_PDU_sessions_ho->ran_param_val.lst = calloc(1, sizeof(ran_param_list_t));
  assert(List_PDU_sessions_ho->ran_param_val.lst != NULL && "Memory exhausted");
  List_PDU_sessions_ho->ran_param_val.lst->sz_lst_ran_param = num_PDU_session;
  List_PDU_sessions_ho->ran_param_val.lst->lst_ran_param = calloc(num_PDU_session, sizeof(lst_ran_param_t));
  assert(List_PDU_sessions_ho->ran_param_val.lst->lst_ran_param != NULL && "Memory exhausted");

  // 8.4.4.1: > PDU session Item for handover, STRUCTURE (len 2)
  lst_ran_param_t *PDU_session_item = &List_PDU_sessions_ho->ran_param_val.lst->lst_ran_param[0];
  PDU_session_item->ran_param_struct.sz_ran_param_struct = 2; // ID 8 (PDU session Item for handover)
  PDU_session_item->ran_param_struct.ran_param_struct = calloc(2, sizeof(seq_ran_param_t));
  assert(PDU_session_item->ran_param_struct.ran_param_struct != NULL && "Memory exhausted");

  // 8.4.4.1: >> PDU Session ID, ELEMENT
  seq_ran_param_t *PDU_Session_ID = &PDU_session_item->ran_param_struct.ran_param_struct[0];
  PDU_Session_ID->ran_param_id = PDU_SESSION_ID_8_4_4_1; // ID 9
  PDU_Session_ID->ran_param_val.type = ELEMENT_KEY_FLAG_TRUE_RAN_PARAMETER_VAL_TYPE;
  PDU_Session_ID->ran_param_val.flag_true = calloc(1, sizeof(ran_parameter_value_t));
  assert(PDU_Session_ID->ran_param_val.flag_false != NULL && "Memory exhausted");
  PDU_Session_ID->ran_param_val.flag_true->type = OCTET_STRING_RAN_PARAMETER_VALUE;

  // Use enum for PDU Session ID
  char pduid_str[2];
  snprintf(pduid_str, sizeof(pduid_str), "%d", PDU_SESSION_ID_5);
  byte_array_t pduid = cp_str_to_ba(pduid_str);
  PDU_Session_ID->ran_param_val.flag_true->octet_str_ran.len = pduid.len;
  PDU_Session_ID->ran_param_val.flag_true->octet_str_ran.buf = pduid.buf;

  // 8.4.4.1: >> List of QoS flows in the PDU session, LIST (len 1)
  seq_ran_param_t *List_of_QoS_flows = &PDU_session_item->ran_param_struct.ran_param_struct[1];
  List_of_QoS_flows->ran_param_id = LIST_OF_QOS_FLOWS_IN_THE_PDU_SESSION_8_4_4_1; // ID 10
  List_of_QoS_flows->ran_param_val.type = LIST_RAN_PARAMETER_VAL_TYPE;
  List_of_QoS_flows->ran_param_val.lst = calloc(1, sizeof(ran_param_list_t));
  assert(List_of_QoS_flows->ran_param_val.lst != NULL && "Memory exhausted");
  List_of_QoS_flows->ran_param_val.lst->sz_lst_ran_param = 1;
  List_of_QoS_flows->ran_param_val.lst->lst_ran_param = calloc(1, sizeof(lst_ran_param_t));
  assert(List_of_QoS_flows->ran_param_val.lst->lst_ran_param != NULL && "Memory exhausted");

  // 8.4.4.1: >>> QoS flow Item, STRUCTURE (len 1)
  lst_ran_param_t *QoS_flow_Item = &List_of_QoS_flows->ran_param_val.lst->lst_ran_param[0];
  QoS_flow_Item->ran_param_struct.sz_ran_param_struct = 1; // ID 11 (QoS flow Item)
  QoS_flow_Item->ran_param_struct.ran_param_struct = calloc(1, sizeof(seq_ran_param_t));
  assert(QoS_flow_Item->ran_param_struct.ran_param_struct != NULL && "Memory exhausted");

  // 8.4.4.1: >>>> QoS Flow Identifier, ELEMENT
  seq_ran_param_t *QoS_Flow_Id = &QoS_flow_Item->ran_param_struct.ran_param_struct[0];
  QoS_Flow_Id->ran_param_id = QOS_FLOW_IDENTIFIER_8_4_4_1; // ID 12
  QoS_Flow_Id->ran_param_val.type = ELEMENT_KEY_FLAG_TRUE_RAN_PARAMETER_VAL_TYPE;
  QoS_Flow_Id->ran_param_val.flag_true = calloc(1, sizeof(ran_parameter_value_t));
  assert(QoS_Flow_Id->ran_param_val.flag_false != NULL && "Memory exhausted");
  QoS_Flow_Id->ran_param_val.flag_true->type = OCTET_STRING_RAN_PARAMETER_VALUE;

  // Use enum for QoS Flow ID
  char qosid_str[3];
  snprintf(qosid_str, sizeof(qosid_str), "%d", QOS_FLOW_ID_1);
  byte_array_t qosid = cp_str_to_ba(qosid_str);
  QoS_Flow_Id->ran_param_val.flag_true->octet_str_ran.len = qosid.len;
  QoS_Flow_Id->ran_param_val.flag_true->octet_str_ran.buf = qosid.buf;

  return;
}

static void gen_List_of_DRBs_for_handover(seq_ran_param_t *List_DRBs_ho) {
  int num_DRBs = 1;
  // 8.4.4.1: List of DRBs for handover, LIST (len 1)
  List_DRBs_ho->ran_param_id = LIST_OF_DRBS_FOR_HANDOVER_8_4_4_1; // ID 13
  List_DRBs_ho->ran_param_val.type = LIST_RAN_PARAMETER_VAL_TYPE;
  List_DRBs_ho->ran_param_val.lst = calloc(1, sizeof(ran_param_list_t));
  assert(List_DRBs_ho->ran_param_val.lst != NULL && "Memory exhausted");
  List_DRBs_ho->ran_param_val.lst->sz_lst_ran_param = num_DRBs;
  List_DRBs_ho->ran_param_val.lst->lst_ran_param = calloc(num_DRBs, sizeof(lst_ran_param_t));
  assert(List_DRBs_ho->ran_param_val.lst->lst_ran_param != NULL && "Memory exhausted");

  // 8.4.4.1: > DRB item for handover, STRUCTURE (len 2)
  lst_ran_param_t *DRB_item_ho = &List_DRBs_ho->ran_param_val.lst->lst_ran_param[0]; // ID 14 (DRB item for handover)

  DRB_item_ho->ran_param_struct.sz_ran_param_struct = 2;
  DRB_item_ho->ran_param_struct.ran_param_struct = calloc(2, sizeof(seq_ran_param_t));
  assert(DRB_item_ho->ran_param_struct.ran_param_struct != NULL && "Memory exhausted");

  // 8.4.4.1: >> DRB ID, ELEMENT
  seq_ran_param_t *DRB_ID = &DRB_item_ho->ran_param_struct.ran_param_struct[0];
  DRB_ID->ran_param_id = DRB_ID_8_4_4_1; // ID 15
  DRB_ID->ran_param_val.type = ELEMENT_KEY_FLAG_TRUE_RAN_PARAMETER_VAL_TYPE;
  DRB_ID->ran_param_val.flag_true = calloc(1, sizeof(ran_parameter_value_t));
  assert(DRB_ID->ran_param_val.flag_false != NULL && "Memory exhausted");
  DRB_ID->ran_param_val.flag_true->type = OCTET_STRING_RAN_PARAMETER_VALUE;
  char DRB_ID_str[] = "3";
  byte_array_t drpID = cp_str_to_ba(DRB_ID_str);
  DRB_ID->ran_param_val.flag_true->octet_str_ran.len = drpID.len;
  DRB_ID->ran_param_val.flag_true->octet_str_ran.buf = drpID.buf;

  // 8.4.4.1: >> List of QoS flows in the DRB, LIST (len 1)
  seq_ran_param_t *List_of_QoS_flows = &DRB_item_ho->ran_param_struct.ran_param_struct[1];
  List_of_QoS_flows->ran_param_id = LIST_OF_QOS_FLOWS_IN_THE_DRB_8_4_4_1; // ID 16
  List_of_QoS_flows->ran_param_val.type = LIST_RAN_PARAMETER_VAL_TYPE;
  List_of_QoS_flows->ran_param_val.lst = calloc(1, sizeof(ran_param_list_t));
  assert(List_of_QoS_flows->ran_param_val.lst != NULL && "Memory exhausted");
  List_of_QoS_flows->ran_param_val.lst->sz_lst_ran_param = 1;
  List_of_QoS_flows->ran_param_val.lst->lst_ran_param = calloc(1, sizeof(lst_ran_param_t));
  assert(List_of_QoS_flows->ran_param_val.lst->lst_ran_param != NULL && "Memory exhausted");

  // 8.4.4.1: >>>QoS flow Item, STRUCTURE (len 1)
  lst_ran_param_t *QoS_flow_Item = &List_of_QoS_flows->ran_param_val.lst->lst_ran_param[0];
  QoS_flow_Item->ran_param_struct.sz_ran_param_struct = 1; // ID 17 (QoS flow Item)
  QoS_flow_Item->ran_param_struct.ran_param_struct = calloc(1, sizeof(seq_ran_param_t));
  assert(QoS_flow_Item->ran_param_struct.ran_param_struct != NULL && "Memory exhausted");

  // 8.4.4.1: >>>>QoS Flow Identifier, ELEMENT
  seq_ran_param_t *QoS_Flow_Id = &QoS_flow_Item->ran_param_struct.ran_param_struct[0];
  QoS_Flow_Id->ran_param_id = QOS_FLOW_IDENTIFIER_8_4_4_1; // ID 18
  QoS_Flow_Id->ran_param_val.type = ELEMENT_KEY_FLAG_TRUE_RAN_PARAMETER_VAL_TYPE;
  QoS_Flow_Id->ran_param_val.flag_true = calloc(1, sizeof(ran_parameter_value_t));
  assert(QoS_Flow_Id->ran_param_val.flag_false != NULL && "Memory exhausted");
  QoS_Flow_Id->ran_param_val.flag_true->type = OCTET_STRING_RAN_PARAMETER_VALUE;
  char QFI_str[] = "10";
  byte_array_t QFI = cp_str_to_ba(QFI_str);
  QoS_Flow_Id->ran_param_val.flag_true->octet_str_ran.len = QFI.len;
  QoS_Flow_Id->ran_param_val.flag_true->octet_str_ran.buf = QFI.buf;

  return;
}

static void gen_List_of_Secondary_cells_to_be_setup(seq_ran_param_t *List_num_2ndCells) {
  int num_2ndCells = 1;
  // 8.4.4.1: List of Secondary cells to be setup, LIST (len 1)
  List_num_2ndCells->ran_param_id = LIST_OF_SECONDARY_CELLS_TO_BE_SETUP_8_4_4_1; // ID 19
  List_num_2ndCells->ran_param_val.type = LIST_RAN_PARAMETER_VAL_TYPE;
  List_num_2ndCells->ran_param_val.lst = calloc(1, sizeof(ran_param_list_t));
  assert(List_num_2ndCells->ran_param_val.lst != NULL && "Memory exhausted");
  List_num_2ndCells->ran_param_val.lst->sz_lst_ran_param = num_2ndCells;
  List_num_2ndCells->ran_param_val.lst->lst_ran_param = calloc(num_2ndCells, sizeof(lst_ran_param_t));
  assert(List_num_2ndCells->ran_param_val.lst->lst_ran_param != NULL && "Memory exhausted");

  // 8.4.4.1: >Secondary cell Item to be setup, STRUCTURE (len 1)
  lst_ran_param_t *secCell_item =
      &List_num_2ndCells->ran_param_val.lst->lst_ran_param[0]; // ID 20 (Secondary cell Item to be setup)

  secCell_item->ran_param_struct.sz_ran_param_struct = 1;
  secCell_item->ran_param_struct.ran_param_struct = calloc(1, sizeof(seq_ran_param_t));
  assert(secCell_item->ran_param_struct.ran_param_struct != NULL && "Memory exhausted");

  // 8.4.4.1: >>Secondary cell ID, ELEMENT
  seq_ran_param_t *secCell_Id = &secCell_item->ran_param_struct.ran_param_struct[0];
  secCell_Id->ran_param_id = SECONDARY_CELL_ID_8_4_4_1; // ID 21
  secCell_Id->ran_param_val.type = ELEMENT_KEY_FLAG_FALSE_RAN_PARAMETER_VAL_TYPE;
  secCell_Id->ran_param_val.flag_false = calloc(1, sizeof(ran_parameter_value_t));
  assert(secCell_Id->ran_param_val.flag_false != NULL && "Memory exhausted");
  secCell_Id->ran_param_val.flag_false->type = OCTET_STRING_RAN_PARAMETER_VALUE;
  char cellID_str[] = "0";
  byte_array_t QFI = cp_str_to_ba(cellID_str);
  secCell_Id->ran_param_val.flag_false->octet_str_ran.len = QFI.len;
  secCell_Id->ran_param_val.flag_false->octet_str_ran.buf = QFI.buf;

  return;
}

static e2sm_rc_ctrl_msg_frmt_1_t gen_rc_ctrl_msg_frmt_1_Handover_Control(global_e2_node_id_t *target_node,
                                                                         uint64_t target_cell_id, bool aligned_nr_cgi) {
  e2sm_rc_ctrl_msg_frmt_1_t dst = {0};

  // Clause 9.2.1.7.1 Control Message Format 1
  dst.sz_ran_param = 4;
  dst.ran_param = calloc(4, sizeof(seq_ran_param_t));
  assert(dst.ran_param != NULL && "Memory exhausted");

  // RAN parameters defined in Clause 8.4.4.1 Handover Control
  gen_Target_Primary_Cell_ID(&dst.ran_param[0], target_node, target_cell_id, aligned_nr_cgi); // ID 1
  gen_List_of_PDU_sessions_for_handover(&dst.ran_param[1]);                                   // ID 7
  gen_List_of_DRBs_for_handover(&dst.ran_param[2]);                                           // ID 13
  gen_List_of_Secondary_cells_to_be_setup(&dst.ran_param[3]);                                 // ID 19

  return dst;
}

static e2sm_rc_ctrl_msg_t gen_handover_rc_ctrl_msg(e2sm_rc_ctrl_msg_e msg_frmt, global_e2_node_id_t *target_node,
                                                   uint64_t target_cell_id, bool aligned_nr_cgi) {
  e2sm_rc_ctrl_msg_t dst = {0};

  // Clause 9.2.1.7.1 Control Message Format 1
  if (msg_frmt == FORMAT_1_E2SM_RC_CTRL_MSG) {
    dst.format = msg_frmt;
    dst.frmt_1 = gen_rc_ctrl_msg_frmt_1_Handover_Control(target_node, target_cell_id, aligned_nr_cgi);
  } else {
    assert(0 != 0 && "not implemented the fill func for this ctrl msg frmt");
  }

  return dst;
}

static ue_id_e2sm_t gen_rc_ue_id(uint64_t ran_ue_id, bool full_identity, uint64_t amf_ue_ngap_id,
                                 uint32_t gnb_cu_ue_f1ap_id, uint16_t mcc, uint16_t mnc, uint8_t mnc_digit_len,
                                 uint8_t amf_region_id, uint16_t amf_set_id, uint8_t amf_pointer) {
  ue_id_e2sm_t ue_id = {.type = GNB_UE_ID_E2SM};
  ue_id.gnb.ran_ue_id = malloc(sizeof(*ue_id.gnb.ran_ue_id));
  *ue_id.gnb.ran_ue_id = ran_ue_id;

  if (full_identity) {
    ue_id.gnb.amf_ue_ngap_id = amf_ue_ngap_id;
    ue_id.gnb.guami.plmn_id = (e2sm_plmn_t){.mcc = mcc, .mnc = mnc, .mnc_digit_len = mnc_digit_len};
    ue_id.gnb.guami.amf_region_id = amf_region_id;
    ue_id.gnb.guami.amf_set_id = amf_set_id;
    ue_id.gnb.guami.amf_ptr = amf_pointer;
    ue_id.gnb.gnb_cu_ue_f1ap_lst_len = 1;
    ue_id.gnb.gnb_cu_ue_f1ap_lst = malloc(sizeof(*ue_id.gnb.gnb_cu_ue_f1ap_lst));
    *ue_id.gnb.gnb_cu_ue_f1ap_lst = gnb_cu_ue_f1ap_id;
  }

  return ue_id;
}

int main(int argc, char *argv[]) {
  // Disable stdout buffering
  setvbuf(stdout, NULL, _IONBF, 0);
  setvbuf(stderr, NULL, _IONBF, 0);

  // Initialize FlexRIC
  fr_args_t args = init_fr_args(argc, argv);
  init_xapp_api(&args);
  // FlexRIC installs its own signal handlers during initialization.
  signal(SIGINT, int_handler);
  signal(SIGTERM, int_handler);
  sleep(1);
  e2_node_arr_xapp_t initial_nodes = e2_nodes_xapp_api();
  printf("Connected E2 nodes = %d\n", initial_nodes.len);
  free_e2_node_arr_xapp(&initial_nodes);

  // Setup server socket
  int server_fd = socket(AF_INET, SOCK_STREAM, 0);
  if (server_fd == -1) {
    perror("ERROR: Socket creation failed");
    exit(EXIT_FAILURE);
  }

  int opt = 1;
  if (setsockopt(server_fd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt))) {
    perror("ERROR: setsockopt failed");
    exit(EXIT_FAILURE);
  }

  struct sockaddr_in address;
  address.sin_family = AF_INET;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  address.sin_port = htons(SERVER_PORT);

  if (bind(server_fd, (struct sockaddr *)&address, sizeof(address)) < 0) {
    perror("bind failed");
    fprintf(stderr, "[xApp] Critical Error: Port %d is already in use. Exiting.\n", SERVER_PORT);
    exit(EXIT_FAILURE);
  }

  if (listen(server_fd, 5) < 0) {
    perror("ERROR: listen failed");
    exit(EXIT_FAILURE);
  }

  printf("[xApp] Listening for handover trigger on port %d...\n", SERVER_PORT);

  fd_set readfds;
  struct timeval tv;

  while (keep_running) {
    FD_ZERO(&readfds);
    FD_SET(server_fd, &readfds);
    tv.tv_sec = 1;
    tv.tv_usec = 0;

    int activity = select(server_fd + 1, &readfds, NULL, NULL, &tv);
    if (activity <= 0 || !keep_running) {
      continue;
    }

    if (FD_ISSET(server_fd, &readfds)) {
      int new_socket = accept(server_fd, NULL, NULL);
      if (new_socket < 0) {
        perror("accept");
        continue;
      }

      char buffer[2048] = {0};
      int total_read = 0;
      struct timeval timeout = {.tv_sec = 1};
      if (setsockopt(new_socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) < 0) {
        perror("setsockopt");
        close(new_socket);
        continue;
      }

      // Loop to read until the full HTTP request is received
      while (keep_running) {
        ssize_t valread = read(new_socket, buffer + total_read, sizeof(buffer) - 1 - total_read);
        if (valread < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK))
          continue;
        if (valread <= 0)
          break;
        total_read += valread;
        buffer[total_read] = '\0';

        char *body_start = strstr(buffer, "\r\n\r\n");
        if (body_start) {
          char *cl_ptr = strstr(buffer, "Content-Length: ");
          if (cl_ptr) {
            int cl = atoi(cl_ptr + 16);
            if (total_read - (body_start + 4 - buffer) >= cl) {
              break; // Received full body
            }
          } else {
            break; // No content length, assume full request received
          }
        }
      }

      if (keep_running && total_read > 0) {

        // Basic JSON parsing
        uint64_t current_ue_id = 0;
        uint64_t current_target_cell = 0;
        uint64_t amf_ue_ngap_id = 0;
        uint64_t gnb_cu_ue_f1ap_id = 0;
        uint64_t ran_ue_id = 0;
        uint64_t mcc = 0;
        uint64_t mnc = 0;
        uint64_t mnc_digit_len = 0;
        uint64_t amf_region_id = 0;
        uint64_t amf_set_id = 0;
        uint64_t amf_pointer = 0;

        read_json_uint64(buffer, "ue_id", &current_ue_id);
        read_json_uint64(buffer, "target_cell", &current_target_cell);
        bool full_identity = read_json_uint64(buffer, "amf_ue_ngap_id", &amf_ue_ngap_id) &&
                             read_json_uint64(buffer, "gnb_cu_ue_f1ap_id", &gnb_cu_ue_f1ap_id) &&
                             read_json_uint64(buffer, "ran_ue_id", &ran_ue_id) &&
                             read_json_uint64(buffer, "mcc", &mcc) && read_json_uint64(buffer, "mnc", &mnc) &&
                             read_json_uint64(buffer, "mnc_digit_len", &mnc_digit_len) &&
                             read_json_uint64(buffer, "amf_region_id", &amf_region_id) &&
                             read_json_uint64(buffer, "amf_set_id", &amf_set_id) &&
                             read_json_uint64(buffer, "amf_pointer", &amf_pointer);

        if ((!full_identity && current_ue_id == 0) || current_target_cell == 0) {
          printf("[xApp] Error: Invalid ue_id (%" PRIu64 ") or target_cell (%" PRIu64 "). Skipping handover.\n",
                 current_ue_id, current_target_cell);
          const char *http_error =
              "HTTP/1.1 400 Bad Request\r\nContent-Type: application/json\r\nConnection: "
              "close\r\n\r\n{\"status\":\"error\", \"message\":\"Missing or invalid ue_id or target_cell.\"}";
          send(new_socket, http_error, strlen(http_error), 0);
        } else {
          printf("[xApp] Trigger received. Handing over UE %" PRIu64 " to Cell %" PRIu64 "\n", current_ue_id,
                 current_target_cell);

          e2_node_arr_xapp_t nodes = e2_nodes_xapp_api();
          e2_node_connected_xapp_t *control_node = NULL;
          size_t control_node_index = 0;
          int control_node_priority = 0;

          for (size_t i = 0; i < nodes.len; ++i) {
            bool supports_rc = false;
            for (size_t j = 0; j < nodes.n[i].len_rf; ++j) {
              if (nodes.n[i].rf[j].id == SM_RC_ID) {
                supports_rc = true;
                break;
              }
            }

            int priority = 0;
            if (nodes.n[i].id.type == ngran_gNB_CUCP) {
              priority = 3;
            } else if (nodes.n[i].id.type == ngran_gNB_CU) {
              priority = 2;
            } else if (nodes.n[i].id.type == ngran_gNB) {
              priority = 1;
            }

            if (priority > 0 && supports_rc && priority > control_node_priority) {
              control_node = &nodes.n[i];
              control_node_index = i;
              control_node_priority = priority;
            } else if (NODE_IS_DU(nodes.n[i].id.type)) {
              printf("[xApp] Skipping node %zu (%s): handover control is handled by the CU\n", i,
                     get_ngran_name(nodes.n[i].id.type));
            }
          }

          global_e2_node_id_t target_identity = {0};
          global_e2_node_id_t *target_node = NULL;
          if (full_identity) {
            target_identity.plmn = (e2ap_plmn_t){.mcc = mcc, .mnc = mnc, .mnc_digit_len = mnc_digit_len};
            target_node = &target_identity;
            printf("[xApp] Using requested PLMN for target NR CGI (MCC: %" PRIu64 ", MNC: %" PRIu64 ")\n", mcc, mnc);
          } else if (control_node != NULL) {
            target_node = &control_node->id;
          }

          rc_ctrl_req_data_t rc_ctrl = {0};
          if (!full_identity) {
            ran_ue_id = current_ue_id;
          }
          ue_id_e2sm_t ue_id_1 = gen_rc_ue_id(ran_ue_id, full_identity, amf_ue_ngap_id, gnb_cu_ue_f1ap_id, mcc, mnc,
                                              mnc_digit_len, amf_region_id, amf_set_id, amf_pointer);

          // Clause 7.6.4 CONTROL Service Style 3: Connected Mode Mobility Control
          // Clause 8.4.4.1 Handover Control (Control Action ID 1)
          rc_ctrl.hdr =
              gen_rc_ctrl_hdr(FORMAT_1_E2SM_RC_CTRL_HDR, ue_id_1, CONNECTED_MODE_MOBILITY, HANDOVER_CONTROL_7_6_4_1);
          rc_ctrl.msg =
              gen_handover_rc_ctrl_msg(FORMAT_1_E2SM_RC_CTRL_MSG, target_node, current_target_cell, full_identity);

          // Free ue_id_1 as rc_ctrl has made a deep copy
          if (ue_id_1.type == GNB_UE_ID_E2SM) {
            free(ue_id_1.gnb.ran_ue_id);
            free(ue_id_1.gnb.gnb_cu_ue_f1ap_lst);
          }

          bool control_success = false;
          if (control_node != NULL) {
            sm_ans_xapp_t ans = control_sm_xapp_api(&control_node->id, SM_RC_ID, &rc_ctrl);
            control_success = ans.success;
            printf("[xApp] Handover request %s for node %zu (%s)\n", control_success ? "accepted" : "failed",
                   control_node_index, get_ngran_name(control_node->id.type));
          } else {
            printf("[xApp] No RC-capable gNB control-plane node is connected\n");
          }

          free_rc_ctrl_req_data(&rc_ctrl);
          free_e2_node_arr_xapp(&nodes);

          const char *http_response;
          if (control_success) {
            http_response =
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n{\"status\":\"ok\"}";
          } else {
            http_response = "HTTP/1.1 502 Bad Gateway\r\nContent-Type: application/json\r\nConnection: "
                            "close\r\n\r\n{\"status\":\"error\"}";
          }
          send(new_socket, http_response, strlen(http_response), 0);
        }
      }
      close(new_socket);
    }
  }

  close(server_fd);
  while (try_stop_xapp_api() == false)
    usleep(1000);

  printf("xApp completed successfully\n");
  return 0;
}
