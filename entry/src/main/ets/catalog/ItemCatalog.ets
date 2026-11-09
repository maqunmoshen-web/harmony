import { ItemType } from '../model/SpacePlan';

export class ItemCatalog {
  static list(): ItemType[] {
    return [
      new ItemType('bed', '床', 120, 200, 'item_bed', '#DCCBAB'),
      new ItemType('desk', '桌子', 120, 60, 'item_desk', '#CBB99D'),
      new ItemType('chair', '椅子', 50, 50, 'item_chair', '#AEBBA9'),
      new ItemType('cabinet', '柜子', 90, 50, 'item_cabinet', '#BCC3B7'),
      new ItemType('display', '展示架', 100, 45, 'item_display', '#D8C9B5'),
      new ItemType('plant', '绿植', 50, 50, 'item_plant', '#7F9C81')
    ];
  }

  static find(id: string): ItemType | undefined {
    const items = ItemCatalog.list();
    for (let i = 0; i < items.length; i++) {
      if (items[i].id === id) {
        return items[i];
      }
    }
    return undefined;
  }

  static label(id: string): string {
    const item = ItemCatalog.find(id);
    return item === undefined ? '未知物件' : item.name;
  }
}
