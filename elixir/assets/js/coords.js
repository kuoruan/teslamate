// WGS-84 与 GCJ-02 之间的坐标转换，基于社区库 gcoord（MIT），与后端
// lib/teslamate/locations/coord_converter.ex 同一算法。仅用于显示：数据库
// 与 API 始终是 WGS-84。不依赖 Leaflet，可在 Node 里直接验证。
import gcoord from "gcoord";

const { transform, WGS84, GCJ02 } = gcoord;

// gcoord 使用 [lng, lat] 顺序，这里统一成 Leaflet 的 [lat, lng]
export const wgsToGcj = (lat, lng) => {
  const [gcjLng, gcjLat] = transform([lng, lat], WGS84, GCJ02);
  return [gcjLat, gcjLng];
};

export const gcjToWgs = (lat, lng) => {
  const [wgsLng, wgsLat] = transform([lng, lat], GCJ02, WGS84);
  return [wgsLat, wgsLng];
};
