import { SpaceTemplate } from '../model/SpacePlan';

export class TemplateCatalog {
  static list(): SpaceTemplate[] {
    return [
      new SpaceTemplate('dorm', '宿舍', 600, 400, 'template_dorm', '床、书桌与收纳的日常尺度'),
      new SpaceTemplate('booth', '社团展位', 400, 300, 'template_booth', '入口、展台与陈列的开放布局')
    ];
  }

  static find(id: string): SpaceTemplate | undefined {
    const templates = TemplateCatalog.list();
    for (let i = 0; i < templates.length; i++) {
      if (templates[i].id === id) {
        return templates[i];
      }
    }
    return undefined;
  }

  static label(id: string): string {
    const template = TemplateCatalog.find(id);
    return template === undefined ? '未知空间' : template.name;
  }
}
