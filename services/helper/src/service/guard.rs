use std::ffi::c_void;
use std::os::windows::ffi::OsStrExt;
use std::ptr::{null, null_mut};
use std::sync::Mutex;

use anyhow::{bail, Context, Result};
use windows_sys::core::GUID;
use windows_sys::Win32::Foundation::HANDLE;
use windows_sys::Win32::NetworkManagement::IpHelper::{
    ConvertInterfaceAliasToLuid, GetIfEntry2, IF_TYPE_PROP_VIRTUAL, MIB_IF_ROW2,
};
use windows_sys::Win32::NetworkManagement::Ndis::{IfOperStatusUp, NET_LUID_LH};
use windows_sys::Win32::NetworkManagement::WindowsFilteringPlatform::*;
use windows_sys::Win32::System::Rpc::RPC_C_AUTHN_WINNT;

const SUBLAYER: GUID = GUID::from_u128(0x35689675_f54d_46e9_ac38_b0281c31182d);
const TUN_ALIAS: &str = "FlClashX Guard";
const LAYERS: [GUID; 2] = [
    FWPM_LAYER_ALE_AUTH_CONNECT_V4,
    FWPM_LAYER_ALE_AUTH_CONNECT_V6,
];

static GUARD: Mutex<Option<Guard>> = Mutex::new(None);

// A dynamic session lives in the helper, independently of FlClashCore.
// Windows removes its filters if the session or helper ends.
struct Guard {
    engine: HANDLE,
    filters: Vec<u64>,
}

impl Drop for Guard {
    fn drop(&mut self) {
        if self.engine != 0 {
            unsafe { FwpmEngineClose0(self.engine) };
        }
    }
}

struct AppId(*mut FWP_BYTE_BLOB);

impl AppId {
    fn bundled_core() -> Result<Self> {
        let path = std::env::current_exe()?.with_file_name("FlClashCore.exe");
        let wide: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
        let mut blob = null_mut();
        check(
            "FwpmGetAppIdFromFileName0",
            unsafe { FwpmGetAppIdFromFileName0(wide.as_ptr(), &mut blob) },
        )?;
        anyhow::ensure!(!blob.is_null(), "WFP did not return a core application ID");
        Ok(Self(blob))
    }
}

impl Drop for AppId {
    fn drop(&mut self) {
        let mut blob = self.0.cast::<c_void>();
        unsafe { FwpmFreeMemory0(&mut blob) };
    }
}

fn check(operation: &str, code: u32) -> Result<()> {
    if code != 0 {
        bail!("{operation} failed (0x{code:08x})");
    }
    Ok(())
}

pub fn arm() -> Result<()> {
    let mut slot = GUARD
        .lock()
        .map_err(|_| anyhow::anyhow!("Guard state unavailable"))?;
    if let Some(guard) = slot.as_mut() {
        return guard.replace_filters(None, false);
    }

    let mut session: FWPM_SESSION0 = unsafe { std::mem::zeroed() };
    session.flags = FWPM_SESSION_FLAG_DYNAMIC;
    session.txnWaitTimeoutInMSec = 1000;
    let mut engine = 0;
    check(
        "FwpmEngineOpen0",
        unsafe {
            FwpmEngineOpen0(null(), RPC_C_AUTHN_WINNT, null(), &session, &mut engine)
        },
    )?;
    let mut guard = Guard {
        engine,
        filters: Vec::new(),
    };
    guard.replace_filters(None, true)?;
    *slot = Some(guard);
    Ok(())
}

pub fn attach_tunnel() -> Result<()> {
    let mut slot = GUARD
        .lock()
        .map_err(|_| anyhow::anyhow!("Guard state unavailable"))?;
    let guard = slot.as_mut().context("Network guard is not armed")?;
    let alias: Vec<u16> = TUN_ALIAS.encode_utf16().chain([0]).collect();
    let mut luid = NET_LUID_LH { Value: 0 };
    check(
        "ConvertInterfaceAliasToLuid",
        unsafe { ConvertInterfaceAliasToLuid(alias.as_ptr(), &mut luid) },
    )?;
    let mut row: MIB_IF_ROW2 = unsafe { std::mem::zeroed() };
    row.InterfaceLuid = luid;
    check("GetIfEntry2", unsafe { GetIfEntry2(&mut row) })?;
    anyhow::ensure!(
        row.Type == IF_TYPE_PROP_VIRTUAL && row.OperStatus == IfOperStatusUp,
        "Expected an active virtual FlClashX Guard adapter"
    );
    guard.replace_filters(Some(unsafe { luid.Value }), false)
}

pub fn release() -> Result<()> {
    let mut slot = GUARD
        .lock()
        .map_err(|_| anyhow::anyhow!("Guard state unavailable"))?;
    if let Some(guard) = slot.as_mut() {
        check("FwpmEngineClose0", unsafe { FwpmEngineClose0(guard.engine) })?;
        guard.engine = 0;
        *slot = None;
    }
    Ok(())
}

impl Guard {
    fn replace_filters(&mut self, tunnel: Option<u64>, create_sublayer: bool) -> Result<()> {
        let app_id = AppId::bundled_core()?;
        check(
            "FwpmTransactionBegin0",
            unsafe { FwpmTransactionBegin0(self.engine, 0) },
        )?;
        let result = (|| {
            if create_sublayer {
                let mut name: Vec<u16> = "FlClashX network guard".encode_utf16().chain([0]).collect();
                let mut sublayer: FWPM_SUBLAYER0 = unsafe { std::mem::zeroed() };
                sublayer.subLayerKey = SUBLAYER;
                sublayer.displayData.name = name.as_mut_ptr();
                sublayer.weight = u16::MAX;
                check(
                    "FwpmSubLayerAdd0",
                    unsafe { FwpmSubLayerAdd0(self.engine, &sublayer, null_mut()) },
                )?;
            }
            for &id in &self.filters {
                check(
                    "FwpmFilterDeleteById0",
                    unsafe { FwpmFilterDeleteById0(self.engine, id) },
                )?;
            }
            let mut ids = Vec::new();
            for layer in LAYERS {
                ids.push(self.add_filter(layer, FWP_ACTION_BLOCK, 1, None)?);
                let loopback = FWPM_FILTER_CONDITION0 {
                    fieldKey: FWPM_CONDITION_FLAGS,
                    matchType: FWP_MATCH_FLAGS_ALL_SET,
                    conditionValue: FWP_CONDITION_VALUE0 {
                        r#type: FWP_UINT32,
                        Anonymous: FWP_CONDITION_VALUE0_0 {
                            uint32: FWP_CONDITION_FLAG_IS_LOOPBACK,
                        },
                    },
                };
                ids.push(self.add_filter(layer, FWP_ACTION_PERMIT, 2, Some(loopback))?);

                let core = FWPM_FILTER_CONDITION0 {
                    fieldKey: FWPM_CONDITION_ALE_APP_ID,
                    matchType: FWP_MATCH_EQUAL,
                    conditionValue: FWP_CONDITION_VALUE0 {
                        r#type: FWP_BYTE_BLOB_TYPE,
                        Anonymous: FWP_CONDITION_VALUE0_0 { byteBlob: app_id.0 },
                    },
                };
                ids.push(self.add_filter(layer, FWP_ACTION_PERMIT, 2, Some(core))?);

                if let Some(mut luid) = tunnel {
                    let adapter = FWPM_FILTER_CONDITION0 {
                        fieldKey: FWPM_CONDITION_IP_LOCAL_INTERFACE,
                        matchType: FWP_MATCH_EQUAL,
                        conditionValue: FWP_CONDITION_VALUE0 {
                            r#type: FWP_UINT64,
                            Anonymous: FWP_CONDITION_VALUE0_0 { uint64: &mut luid },
                        },
                    };
                    ids.push(self.add_filter(layer, FWP_ACTION_PERMIT, 2, Some(adapter))?);
                }
            }
            check(
                "FwpmTransactionCommit0",
                unsafe { FwpmTransactionCommit0(self.engine) },
            )?;
            Ok(ids)
        })();
        match result {
            Ok(ids) => {
                self.filters = ids;
                Ok(())
            }
            Err(error) => {
                unsafe { FwpmTransactionAbort0(self.engine) };
                Err(error)
            }
        }
    }

    fn add_filter(
        &self,
        layer: GUID,
        action: FWP_ACTION_TYPE,
        weight: u8,
        mut condition: Option<FWPM_FILTER_CONDITION0>,
    ) -> Result<u64> {
        let mut filter: FWPM_FILTER0 = unsafe { std::mem::zeroed() };
        let mut name: Vec<u16> = "FlClashX egress guard".encode_utf16().chain([0]).collect();
        filter.displayData.name = name.as_mut_ptr();
        filter.layerKey = layer;
        filter.subLayerKey = SUBLAYER;
        filter.action.r#type = action;
        // Permit exceptions are soft. Filters from other sublayers can still block.
        if action == FWP_ACTION_BLOCK {
            filter.flags = FWPM_FILTER_FLAG_CLEAR_ACTION_RIGHT;
        }
        filter.weight = FWP_VALUE0 {
            r#type: FWP_UINT8,
            Anonymous: FWP_VALUE0_0 { uint8: weight },
        };
        if let Some(condition) = condition.as_mut() {
            filter.filterCondition = condition;
            filter.numFilterConditions = 1;
        }
        let mut id = 0;
        check(
            "FwpmFilterAdd0",
            unsafe { FwpmFilterAdd0(self.engine, &filter, null_mut(), &mut id) },
        )?;
        Ok(id)
    }
}
