// 底图入口：服务端下发的底图清单 + 浏览器偏好。
//
// GCJ-02 底图用 Leaflet 公开扩展点 L.CRS/L.Projection 换掉投影：地图内部
// 像素空间即是该底图的瓦片网格，对外坐标仍是 WGS-84，调用方无需转换。
import { CRS, Projection, LatLng } from "leaflet";
import { gcjToWgs, wgsToGcj } from "./coords";

const STORAGE_KEY = "teslamate_basemap";

const GCJ02 = {
  ...CRS.EPSG3857,
  code: "TESLAMATE:GCJ02",
  projection: {
    ...Projection.SphericalMercator,
    project: (latlng) =>
      Projection.SphericalMercator.project(
        new LatLng(...wgsToGcj(latlng.lat, latlng.lng)),
      ),
    unproject: (point) => {
      const { lat, lng } = Projection.SphericalMercator.unproject(point);
      return new LatLng(...gcjToWgs(lat, lng));
    },
  },
};

const CRS_BY_COORD = { gcj: GCJ02, wgs: CRS.EPSG3857 };

// 只在服务端下发的底图里选：浏览器偏好 > 服务端默认 > 第一项
const selectLayer = ({ layers, default: defaultKey }) => {
  const preferred = readPreference();

  return (
    layers.find((l) => l.key === preferred) ||
    layers.find((l) => l.key === defaultKey) ||
    layers[0]
  );
};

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
  } catch {
    // 存不下来：选择只在这次页面里生效
  }
}

// 地图钩子的唯一入口：要建哪张瓦片层，用哪个坐标系
export const basemapFor = (tileLayer) => {
  const layer = selectLayer(tileLayer);
  return { layer, crs: CRS_BY_COORD[layer.coord] || CRS.EPSG3857 };
};

// 底图选择控件：切换后整页刷新，让新投影在建图时生效
export const BaseMapSelect = {
  mounted() {
    const tileLayer = JSON.parse(this.el.dataset.tileLayer);
    const current = selectLayer(tileLayer);

    for (const layer of tileLayer.layers) {
      const option = document.createElement("option");
      option.value = layer.key;
      option.text = layer.label;
      option.selected = layer.key === current.key;
      this.el.appendChild(option);
    }

    this.handleChange = () => {
      writePreference(this.el.value);
      window.location.reload();
    };
    this.el.addEventListener("change", this.handleChange);
  },

  destroyed() {
    this.el.removeEventListener("change", this.handleChange);
  },
};
