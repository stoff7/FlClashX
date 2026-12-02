use std::ffi::c_void;
use std::os::windows::ffi::OsStrExt;
use std::ptr::{null, null_mut};
use std::sync::Mutex;

use anyhow::{bail, Context, Result};
use windows_sys::core::GUID;
use windows_sys::Win32::Foundation::{
    FWP_E_ALREADY_EXISTS, FWP_E_FILTER_NOT_FOUND, FWP_E_SUBLAYER_NOT_FOUND, HANDLE,
};
use windows_sys::Win32::NetworkManagement::IpHelper::{
    ConvertInterfaceAliasToLuid, GetIfEntry2, IF_TYPE_PROP_VIRTUAL, MIB_IF_ROW2,
};
use windows_sys::Win32::NetworkManagement::Ndis::{IfOperStatusUp, NET_LUID_LH};
use windows_sys::Win32::NetworkManagement::WindowsFilteringPlatform::*;
use windows_sys::Win32::System::Rpc::RPC_C_AUTHN_WINNT;

const SUBLAYER: GUID = GUID::from_u128(0x35689675_f54d_46e9_ac38_b0281c31182d);
// Keep these keys stable so an elevated helper can recover across app versions.
const PERSISTENT_SUBLAYER: GUID = GUID::from_u128(0x9a99bb8e_4be2_4ed5_95dc_40b95881c1ab);
const PERSISTENT_FILTER_KEYS: [GUID; 6] = [
    GUID::from_u128(0xdc11f61c_87c2_4778_b80e_1568c2f02105),
    GUID::from_u128(0xdc11f61c_87c2_4778_b80e_1568c2f02106),
    GUID::from_u128(0xdc11f61c_87c2_4778_b80e_1568c2f02107),
    GUID::from_u128(0xdc11f61c_87c2_4778_b80e_1568c2f02108),
    GUID::from_u128(0xdc11f61c_87c2_4778_b80e_1568c2f02109),
    GUID::from_u128(0xdc11f61c_87c2_4778_b80e_1568c2f0210a),
];
const BOOT_FILTERS: [(GUID, GUID); 2] = [
    (
        FWPM_LAYER_OUTBOUND_IPPACKET_V4,
        GUID::from_u128(0xdc11f61c_87c2_4778_b80e_1568c2f0210b),
    ),
    (
        FWPM_LAYER_OUTBOUND_IPPACKET_V6,
        GUID::from_u128(0xdc11f61c_87c2_4778_b80e_1568c2f0210c),
    ),
];
const TUN_ALIAS: &str = "FlClashX Guard";
const LAYERS: [GUID; 2] = [
    FWPM_LAYER_ALE_AUTH_CONNECT_V4,
    FWPM_LAYER_ALE_AUTH_CONNECT_V6,
];

static GUARD: Mutex<Option<Guard>> = Mutex::new(None);

// The service owns the dynamic filters. The persistent base policy uses a
// separate engine session and never stores the current adapter LUID.
struct Guard {
    engine: HANDLE,
    filters: Vec<u64>,
    persistent: bool,
}

enum StoredFilter {
    Persistent(GUID),
    BootTime(GUID),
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

pub fn arm(persistent: bool) -> Result<()> {
    let mut slot = GUARD
        .lock()
        .map_err(|_| anyhow::anyhow!("Guard state unavailable"))?;
    if let Some(guard) = slot.as_mut() {
        anyhow::ensure!(
            guard.persistent == persistent,
            "Release the active network guard before changing its mode"
        );
        if persistent {
            guard.replace_filters(None, false)?;
            return activate_persistent();
        }
        return guard.replace_filters(None, false);
    }

    let mut guard = Guard::open(FWPM_SESSION_FLAG_DYNAMIC)?;
    guard.persistent = persistent;
    if persistent {
        activate_persistent()?;
    } else {
        let mut sublayer = null_mut();
        let code = unsafe {
            FwpmSubLayerGetByKey0(guard.engine, &PERSISTENT_SUBLAYER, &mut sublayer)
        };
        if code == 0 {
            let mut allocation = sublayer.cast::<c_void>();
            unsafe { FwpmFreeMemory0(&mut allocation) };
            bail!("Release the persistent network guard before changing its mode");
        }
        if code != FWP_E_SUBLAYER_NOT_FOUND as u32 {
            check("FwpmSubLayerGetByKey0", code)?;
        }
        guard.replace_filters(None, true)?;
    }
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
    recover_persistent()
}

pub fn recover_persistent() -> Result<()> {
    let guard = Guard::open(0)?;
    guard.transaction(|| {
        guard.delete_stored_filters()?;
        let code = unsafe { FwpmSubLayerDeleteByKey0(guard.engine, &PERSISTENT_SUBLAYER) };
        if code != FWP_E_SUBLAYER_NOT_FOUND as u32 {
            check("FwpmSubLayerDeleteByKey0", code)?;
        }
        Ok(())
    })
}

fn activate_persistent() -> Result<()> {
    let app_id = AppId::bundled_core()?;
    let mut guard = Guard::open(0)?;
    guard.persistent = true;
    guard.transaction(|| {
        guard.create_sublayer()?;
        guard.delete_stored_filters()?;
        for (index, layer) in LAYERS.into_iter().enumerate() {
            let offset = index * 3;
            let keys = PERSISTENT_FILTER_KEYS[offset..offset + 3].try_into()?;
            guard.add_base_filters(layer, &app_id, Some(keys))?;
        }
        // Before BFE starts, block outbound IPv4/IPv6 at the packet layers.
        // The runtime ALE filters take over once BFE starts.
        for (layer, key) in BOOT_FILTERS {
            guard.add_filter(
                layer,
                FWP_ACTION_BLOCK,
                1,
                None,
                Some(StoredFilter::BootTime(key)),
            )?;
        }
        Ok(())
    })
}

impl Guard {
    fn open(flags: u32) -> Result<Self> {
        let mut session: FWPM_SESSION0 = unsafe { std::mem::zeroed() };
        session.flags = flags;
        session.txnWaitTimeoutInMSec = 1000;
        let mut engine = 0;
        check("FwpmEngineOpen0", unsafe {
            FwpmEngineOpen0(null(), RPC_C_AUTHN_WINNT, null(), &session, &mut engine)
        })?;
        Ok(Self {
            engine,
            filters: Vec::new(),
            persistent: false,
        })
    }

    fn sublayer(&self) -> GUID {
        if self.persistent {
            PERSISTENT_SUBLAYER
        } else {
            SUBLAYER
        }
    }

    fn create_sublayer(&self) -> Result<()> {
        let mut name: Vec<u16> = "FlClashX network guard".encode_utf16().chain([0]).collect();
        let mut sublayer: FWPM_SUBLAYER0 = unsafe { std::mem::zeroed() };
        sublayer.subLayerKey = self.sublayer();
        sublayer.displayData.name = name.as_mut_ptr();
        sublayer.weight = u16::MAX;
        if self.persistent {
            sublayer.flags = FWPM_SUBLAYER_FLAG_PERSISTENT;
        }
        let code = unsafe { FwpmSubLayerAdd0(self.engine, &sublayer, null_mut()) };
        if self.persistent && code == FWP_E_ALREADY_EXISTS as u32 {
            return Ok(());
        }
        check("FwpmSubLayerAdd0", code)
    }

    fn delete_stored_filters(&self) -> Result<()> {
        let keys = PERSISTENT_FILTER_KEYS
            .iter()
            .chain(BOOT_FILTERS.iter().map(|(_, key)| key));
        for key in keys {
            let code = unsafe { FwpmFilterDeleteByKey0(self.engine, key) };
            if code != FWP_E_FILTER_NOT_FOUND as u32 {
                check("FwpmFilterDeleteByKey0", code)?;
            }
        }
        Ok(())
    }

    fn transaction<T>(&self, apply: impl FnOnce() -> Result<T>) -> Result<T> {
        check(
            "FwpmTransactionBegin0",
            unsafe { FwpmTransactionBegin0(self.engine, 0) },
        )?;
        let result = apply().and_then(|value| {
            check("FwpmTransactionCommit0", unsafe {
                FwpmTransactionCommit0(self.engine)
            })?;
            Ok(value)
        });
        if result.is_err() {
            unsafe { FwpmTransactionAbort0(self.engine) };
        }
        result
    }

    fn replace_filters(&mut self, tunnel: Option<u64>, create_sublayer: bool) -> Result<()> {
        let app_id = if self.persistent {
            None
        } else {
            Some(AppId::bundled_core()?)
        };
        self.filters = self.transaction(|| {
            if create_sublayer {
                self.create_sublayer()?;
            }
            for &id in &self.filters {
                check(
                    "FwpmFilterDeleteById0",
                    unsafe { FwpmFilterDeleteById0(self.engine, id) },
                )?;
            }
            let mut ids = Vec::new();
            for layer in LAYERS {
                if let Some(app_id) = &app_id {
                    ids.extend(self.add_base_filters(layer, app_id, None)?);
                }
                if let Some(mut luid) = tunnel {
                    let adapter = FWPM_FILTER_CONDITION0 {
                        fieldKey: FWPM_CONDITION_IP_LOCAL_INTERFACE,
                        matchType: FWP_MATCH_EQUAL,
                        conditionValue: FWP_CONDITION_VALUE0 {
                            r#type: FWP_UINT64,
                            Anonymous: FWP_CONDITION_VALUE0_0 { uint64: &mut luid },
                        },
                    };
                    ids.push(self.add_filter(layer, FWP_ACTION_PERMIT, 2, Some(adapter), None)?);
                }
            }
            Ok(ids)
        })?;
        Ok(())
    }

    fn add_base_filters(
        &self,
        layer: GUID,
        app_id: &AppId,
        keys: Option<[GUID; 3]>,
    ) -> Result<[u64; 3]> {
        let [block_key, loopback_key, core_key] = keys.map_or([None, None, None], |keys| {
            keys.map(|key| Some(StoredFilter::Persistent(key)))
        });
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
        let core = FWPM_FILTER_CONDITION0 {
            fieldKey: FWPM_CONDITION_ALE_APP_ID,
            matchType: FWP_MATCH_EQUAL,
            conditionValue: FWP_CONDITION_VALUE0 {
                r#type: FWP_BYTE_BLOB_TYPE,
                Anonymous: FWP_CONDITION_VALUE0_0 { byteBlob: app_id.0 },
            },
        };
        Ok([
            self.add_filter(layer, FWP_ACTION_BLOCK, 1, None, block_key)?,
            self.add_filter(layer, FWP_ACTION_PERMIT, 2, Some(loopback), loopback_key)?,
            self.add_filter(layer, FWP_ACTION_PERMIT, 2, Some(core), core_key)?,
        ])
    }

    fn add_filter(
        &self,
        layer: GUID,
        action: FWP_ACTION_TYPE,
        weight: u8,
        mut condition: Option<FWPM_FILTER_CONDITION0>,
        stored: Option<StoredFilter>,
    ) -> Result<u64> {
        let mut filter: FWPM_FILTER0 = unsafe { std::mem::zeroed() };
        let mut name: Vec<u16> = "FlClashX egress guard".encode_utf16().chain([0]).collect();
        filter.displayData.name = name.as_mut_ptr();
        filter.layerKey = layer;
        filter.subLayerKey = self.sublayer();
        filter.action.r#type = action;
        // Permit exceptions are soft. Filters from other sublayers can still block.
        if action == FWP_ACTION_BLOCK {
            filter.flags = FWPM_FILTER_FLAG_CLEAR_ACTION_RIGHT;
        }
        match stored {
            Some(StoredFilter::Persistent(key)) => {
                filter.filterKey = key;
                filter.flags |= FWPM_FILTER_FLAG_PERSISTENT;
            }
            Some(StoredFilter::BootTime(key)) => {
                filter.filterKey = key;
                filter.flags |= FWPM_FILTER_FLAG_BOOTTIME;
            }
            None => {}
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
