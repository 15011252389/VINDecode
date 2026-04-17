# VINDecode App Icon 尺寸清单

## 主图（必须，App Store Connect 上传用）
| 尺寸 | 用途 | 文件名 |
|------|------|--------|
| 1024 × 1024 px | App Store 列表页 | `iTunesArtwork@1x.png` |

## iOS App Icon（所有设备必须）

### iPhone
| 尺寸 | Scale | 文件名 | @数值 |
|------|-------|--------|-------|
| 60 × 60 | @2x | Icon-App-60x60@2x.png | 120×120 |
| 60 × 60 | @3x | Icon-App-60x60@3x.png | 180×180 |

### iPad
| 尺寸 | Scale | 文件名 | @数值 |
|------|-------|--------|-------|
| 76 × 76 | @1x | Icon-App-76x76@1x.png | 76×76 |
| 76 × 76 | @2x | Icon-App-76x76@2x.png | 152×152 |

### iPad Pro (12.9")
| 尺寸 | Scale | 文件名 | @数值 |
|------|-------|--------|-------|
| 83.5 × 83.5 | @2x | Icon-App-83.5x83.5@2x.png | 167×167 |

### App Store（自动从 1024 生成，但最好手动提供）
| 尺寸 | 文件名 |
|------|--------|
| 512 × 512 | iTunesArtwork@2x.png |

## 快速生成方法

### 方法一：ImageMagick（推荐）
```bash
# 安装
brew install imagemagick

# 从 1024 主图生成所有尺寸
convert 1024.png -resize 180x180 Icon-App-60x60@3x.png
convert 1024.png -resize 120x120 Icon-App-60x60@2x.png
convert 1024.png -resize 167x167 Icon-App-83.5x83.5@2x.png
convert 1024.png -resize 152x152 Icon-App-76x76@2x.png
convert 1024.png -resize 76x76 Icon-App-76x76@1x.png
```

### 方法二：在线工具
- **App Icon Generator**: https://appicon.co/
- **Make Icon**: https://icon.kitchen/
- 上传 1024×1024 图，自动生成全部尺寸

### 方法三：Figma
1. 创建 1024×1024 画板
2. 导出时选择 "iOS App Icon" preset
3. 自动导出全部尺寸

## 放置位置

```
VINDecode/
└── Assets.xcassets/
    └── AppIcon.appiconset/
        ├── Contents.json          ← 编辑此文件
        ├── Icon-App-60x60@2x.png   ← iPhone 4s/5/6
        ├── Icon-App-60x60@3x.png   ← iPhone 6+/7+/8+/X...
        ├── Icon-App-76x76@1x.png   ← iPad
        ├── Icon-App-76x76@2x.png   ← iPad
        ├── Icon-App-83.5x83.5@2x.png ← iPad Pro
        ├── iTunesArtwork@1x.png    ← App Store 1024
        └── iTunesArtwork@2x.png    ← App Store 512
```

## Contents.json 示例
```json
{
  "images" : [
    {
      "idiom" : "iphone",
      "scale" : "2x",
      "size" : "60x60"
    },
    {
      "idiom" : "iphone",
      "scale" : "3x",
      "size" : "60x60"
    },
    {
      "idiom" : "ipad",
      "scale" : "1x",
      "size" : "76x76"
    },
    {
      "idiom" : "ipad",
      "scale" : "2x",
      "size" : "76x76"
    },
    {
      "idiom" : "ipad",
      "scale" : "2x",
      "size" : "83.5x83.5"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
```

## App Store 截屏要求

| 设备 | 尺寸 | 数量 |
|------|------|------|
| iPhone 6.7寸 | 1290 × 2796 px | 最少 1 张 |
| iPhone 6.5寸 | 1242 × 2688 px | 最少 1 张 |
| iPhone 5.5寸 | 1242 × 2208 px | 最少 1 张 |
| iPad Pro 12.9寸 | 2048 × 2732 px | 最少 1 张 |

**快速方法**：用真机截屏，或用 Xcode Simulator 截图。

---
*此文件由 WorkBuddy 自动生成 | 更新日期: 2026-04-16*
