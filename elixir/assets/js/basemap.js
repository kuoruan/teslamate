// 底图入口：服务端下发的底图清单 + 浏览器偏好。
//
// GCJ-02 底图用 Leaflet 公开扩展点 L.CRS/L.Projection 换掉投影：地图内部
// 像素空间即是该底图的瓦片网格，对外坐标仍是 WGS-84，调用方无需转换。
import { CRS, Projection, LatLng, TileLayer, Control } from "leaflet";
import gcoord from "gcoord";

const { transform, WGS84, GCJ02: GCJ02_COORD } = gcoord;

const STORAGE_KEY = "teslamate_basemap";

const GCJ02 = {
  ...CRS.EPSG3857,
  code: "TESLAMATE:GCJ02",
  projection: {
    ...Projection.SphericalMercator,
    project: (latlng) => {
      // WGS-84 -> GCJ-02：在 GCJ 瓦片网格上定位
      const [gcjLng, gcjLat] = transform(
        [latlng.lng, latlng.lat],
        WGS84,
        GCJ02_COORD,
      );
      return Projection.SphericalMercator.project(new LatLng(gcjLat, gcjLng));
    },
    unproject: (point) => {
      const { lat, lng } = Projection.SphericalMercator.unproject(point);
      // GCJ-02 -> WGS-84：对外坐标还原
      const [wgsLng, wgsLat] = transform([lng, lat], GCJ02_COORD, WGS84);
      return new LatLng(wgsLat, wgsLng);
    },
  },
};

const CRS_BY_COORD = { gcj: GCJ02, wgs: CRS.EPSG3857 };

function readPreference() {
  try {
    return localStorage.getItem(STORAGE_KEY);
  } catch {
    return null; // 隐私模式下不支持存储
  }
}

function writePreference(key) {
  try {
    localStorage.setItem(STORAGE_KEY, key);
    return true;
  } catch {
    return false; // 隐私模式等：选择只在这次页面里生效
  }
}

// 会话内偏好：localStorage 不可用时，本次页面内的切换仍保持一致。
let sessionKey = null;

// 地图钩子的唯一入口：要建哪张瓦片层，用哪个坐标系
// （会话偏好 > 浏览器偏好 > 服务端默认 > 第一项）
export const basemapFor = ({ layers, default: defaultKey }) => {
  let layer = layers.find((l) => l.key === sessionKey);
  if (!layer) {
    const preferred = readPreference();
    layer =
      layers.find((l) => l.key === preferred) ||
      layers.find((l) => l.key === defaultKey) ||
      layers[0];
  }
  return { layer, crs: CRS_BY_COORD[layer.coord] || CRS.EPSG3857 };
};

// 地图内原生底图切换控件：同系原生换层不刷新；跨系延后整页刷新
//（Leaflet 不支持运行时换 CRS）。
export const addBasemapControl = (map, tileLayer, current, base) => {
  const baseLayers = {};

  for (const layer of tileLayer.layers) {
    baseLayers[layer.label] =
      layer.key === current.key
        ? base
        : new TileLayer(layer.url, layer.options);
  }

  if (Object.keys(baseLayers).length <= 1) return;

  const control = new Control.Layers(baseLayers, null, {
    position: "bottomleft",
  }).addTo(map);

  let activeKey = current.key;
  let timer = null;
  let syncing = false;

  const clearTimer = () => {
    if (timer !== null) {
      window.clearTimeout(timer);
      timer = null;
    }
  };

  // 只换同系图层（syncing 下不触发回写）。activeKey 始终是最后一个
  // 同系有效 key，供失败恢复和连续选择使用。
  const applyKey = (key) => {
    const target = tileLayer.layers.find((l) => l.key === key);
    if (!target) return false;
    if (target.coord !== current.coord) return false;

    const layer = baseLayers[target.label];
    if (!layer) return false;
    syncing = true;
    try {
      // 只清理本控件登记的瓦片层（不碰 Hybrid）；跨系原生换层可能留下
      // 异系实例，即使目标已在层上也要走清理。
      for (const candidate of Object.values(baseLayers)) {
        if (candidate !== layer && map.hasLayer(candidate)) {
          map.removeLayer(candidate);
        }
      }
      if (!map.hasLayer(layer)) layer.addTo(map);
    } finally {
      syncing = false;
    }
    activeKey = target.key;
    return true;
  };

  const handleChange = (e) => {
    if (syncing) return;
    const next = tileLayer.layers.find((l) => l.label === e.name);
    if (!next) return;
    clearTimer();

    if (next.coord === current.coord) {
      // 同系：原生换层已完成，这里只做状态对齐；点回同系即取消待执行的
      // 跨系刷新。
      sessionKey = next.key;
      writePreference(next.key);
      applyKey(next.key);
      window.dispatchEvent(
        new CustomEvent("teslamate:basemap-sync", {
          detail: { key: next.key },
        }),
      );
      return;
    }

    const fromKey = activeKey;
    sessionKey = next.key;

    if (!writePreference(next.key)) {
      // 跨系且存不下偏好：刷新后会回到旧底图，延后恢复并提示。
      timer = window.setTimeout(() => {
        timer = null;
        sessionKey = fromKey;
        applyKey(fromKey);
        console.warn("teslamate: basemap preference not saved");
      }, 0);
      return;
    }

    // 跨系：先回退原图层（避免刷新前停留在错位图层上），再延后刷新；
    // 回退异常也不能吞掉刷新。
    timer = window.setTimeout(() => {
      timer = null;
      try {
        applyKey(fromKey);
      } finally {
        window.location.reload();
      }
    }, 0);
  };
  map.on("baselayerchange", handleChange);

  const handleSync = (e) => {
    // 同系同步：按实际图层恢复并取消待执行的刷新/恢复（即使 key 未变，
    // 跨系原生换层也可能已污染图层）。
    const target = tileLayer.layers.find((l) => l.key === e.detail.key);
    if (!target || target.coord !== current.coord) return;
    if (applyKey(e.detail.key)) clearTimer();
  };
  window.addEventListener("teslamate:basemap-sync", handleSync);

  const cleanup = () => {
    clearTimer();
    window.removeEventListener("teslamate:basemap-sync", handleSync);
    map.off("baselayerchange", handleChange);
    map.removeControl(control);
  };
  map.once("unload", cleanup);
};
